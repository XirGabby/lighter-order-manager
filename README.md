# LighterOrderManager

One contract that owns its own Lighter Core master account and manages a
post-only limit order on the ETH perpetual market of the **Lighter EVM
devnet** (chain 19529) — the exact loop the devnet exists to demonstrate:
fund Core → place an order → read its live status back on-chain → cancel it.

> **Status: DEPLOYED + VERIFIED on the Lighter EVM devnet 2026-11-28.**
> Contract: `0xbcB16F918E894C1A31cd30bc2B98c266D3AF60cD`
> (explorer: https://evm-explorer.devnet.lighterevm.axiom.xyz/address/0xbcb16f918e894c1a31cd30bc2b98c266d3af60cd).
> Deploy tx `0x38c75d8a638233361d43789e723af05df76d737840c0735bb0b8b522cea4f48e`,
> block 448,323, gas used 1,226,018, status success. Source verified on the
> explorer (exact match, solc 0.8.26). Next: claim 100 test USDC to the
> contract address on the faucet page, then `fundCore(100000000)`.
> No real money anywhere; testnet only.

Built as part of the Axiom / OpenVM footprint work. Not affiliated with
Lighter or Axiom. Not to be confused with Axiom Trade (axiom.trade) — a
different company.

## The contract

`src/LighterOrderManager.sol` (Solidity 0.8.26, no dependencies beyond the
predeploy interfaces). The deployer is the immutable `owner`; every write is
`onlyOwner`, because Core treats the immediate EVM caller as the authority
for a contract-controlled account.

| Function | What it does |
| --- | --- |
| `fundCore(uint256 usdcAmount)` | Approves the interop manager and sends USDC to this contract's Core master account (Perps route). First call creates the Core account. Returns the Core `reqId`. |
| `syncAccountIndex()` | Reads the Core account index from `READ_CORE` and caches it. Call after `fundCore` has been processed by Core. |
| `accountIndex()` | View: `(bool found, uint48 index)` for this contract (`READ_CORE` 0x0009). |
| `coreCollateral()` | View: `(bool found, int128 collateralBaseAmount)` in USDC base units (`READ_CORE` 0x0001). |
| `marketInfo()` | View: `(bool found, uint64 markPrice, uint64 indexPrice, uint64 minBaseAmount, uint64 minQuoteAmount, uint32 quoteMultiplier)` for the ETH perp (`READ_CORE` 0x0005). |
| `placeBid(uint48 amount, uint32 price)` | Submits a post-only limit bid on the ETH perp. Returns the Core `reqId`. |
| `orderResult(uint64 reqId)` | View: `(uint8 status, uint64 orderIndex, uint32 errorCode)` for a submitted write (`READ_CORE` 0x0000). Status 0 = unprocessed, 1 = success, 2 = failed. |
| `orderStatus(uint64 orderIndex)` | View: `(bool found, uint8 status, uint48 filledBaseAmount, uint48 amount, uint32 price, uint32 triggerPrice)` (`READ_CORE` 0x000A). Status 2 = open, 4 = canceled. |
| `cancel(uint64 orderIndex)` | Cancels one order by its Core-assigned index. Returns the `reqId`. |
| `cancelAll()` | Cancels all open orders for this account. Returns the `reqId`. |

Core writes are **asynchronous**: a successful EVM transaction only proves
the request was *submitted*. Poll `orderResult(reqId)` from a later block —
the result is never available in the submitting transaction.

## Order sizing (computed at deploy time from the live mark price)

- **Amount: 0.01 ETH → `amount = 100`** (ETH perp `size_decimals` 4; above
  the `min_base` of 50).
- **Price: 5% below the live ETH mark price**, rounded to cents
  (`price_decimals` 2). At the 2026-11-28 mark of $1,647.31 that is
  ≈ $1,565.00 → `price = 156500`. Quote value ≈ $15.65, above the $10
  `min_quote`.
- **Collateral: 100 USDC** from the faucet (100,000,000 smallest units),
  far above the ~$15.65 order value.
- **Expiry: 1 hour** from the placing block. The bid is priced to rest, not
  fill, so the full lifecycle is observable with zero position risk.

## Chain facts (verified live 2026-11-28)

| Item | Value |
| --- | --- |
| EVM chain | Lighter EVM devnet, chain ID **19529** |
| EVM RPC | https://evm-rpc.devnet.lighterevm.axiom.xyz |
| Explorer | https://evm-explorer.devnet.lighterevm.axiom.xyz |
| Core API | https://core-api.devnet.lighterevm.axiom.xyz |
| Faucet | https://faucet.devnet.lighterevm.axiom.xyz (`evm-eth` 0.01 ETH, `evm-usdc` 100 USDC per claim) |
| USDC (devnet) | `0x10846f5B52bf7962FaBAC54EbBf981A03acdBE1a`, Core asset index 3, tickSize 1 |
| ETH perp | market index 0, `size_decimals` 4, `price_decimals` 2 |

Predeploys: `READ_CORE` `0x6600…0000`, `EvmInteropManager` `0x6600…0001`,
`EvmToCoreMessenger` `0x6600…0003`, `EvmToCoreEntrypoint` `0x6600…0009`.

## Build & test

```shell
forge build
forge test
```

`foundry.toml` pins solc 0.8.26 and `evm_version = "cancun"`: the devnet
targets Fusaka BPO2, but this contract uses no post-Cancun opcodes, so
Cancun-targeted bytecode deploys and runs there unchanged.

Tests (`test/LighterOrderManager.t.sol`, 12 tests) etch mocks onto the real
predeploy addresses and mock `READ_CORE` responses, covering: the exact
`createOrder` calldata the contract submits (every field, including the 1h
expiry and the incrementing client order index), the scaling math above,
access-control reverts for non-owners, and decoding of every `READ_CORE`
read (account index, tx status incl. the 6510 error path, order status,
collateral, market info).

## Deploy (done 2026-11-28)

```shell
export PATH="$HOME/.foundry/bin:$PATH"
# 0. Pre-flight: chain-id 19529, block 448,303, deploy wallet balance
#    exactly 0.01 test ETH (faucet claim landed).
forge create --broadcast --rpc-url https://evm-rpc.devnet.lighterevm.axiom.xyz \
  --chain-id 19529 --private-key "$PRIVATE_KEY" \
  src/LighterOrderManager.sol:LighterOrderManager
# Deployed to 0xbcB16F918E894C1A31cd30bc2B98c266D3AF60cD
# Tx 0x38c75d8a638233361d43789e723af05df76d737840c0735bb0b8b522cea4f48e,
# block 448,323, gas used 1,226,018, status 1.
# Verified on the explorer with forge verify-contract (--verifier blockscout):
# "Pass - Verified", is_verified true, exact match, solc v0.8.26.
# Next: claim 100 test USDC to the contract address on the faucet page,
# then fundCore(100000000) -> syncAccountIndex() -> placeBid(100, <price>)
# -> poll orderResult(reqId) -> orderStatus(orderIndex) -> cancel(...)
```

## Notes: docs vs. live behaviour (checked 2026-11-28)

- **0x0009 account-index read: no ambiguity.** The docs give the exact
  input `abi.encodePacked(uint16(0x0009), accountAddress)` and output
  `abi.encode(true, abi.encode(accountIndex))`; the contract implements
  exactly that.
- **`sendToCore` amount units: no ambiguity.** The docs say the amount is
  in the token's smallest units on EVM and must be a multiple of
  `tickSize`; USDC `tickSize` is 1, so 100 USDC = 100,000,000 EVM units =
  100,000,000 Core base units. The implementation ABI confirms the
  parameter is `uint256 amount`.
- **One plan deviation, forced by Solidity:** the plan specified both a
  `uint48 public accountIndex` state variable and an `accountIndex()` view
  function — the two collide. The state is named `cachedAccountIndex`
  instead, set by the added `syncAccountIndex()` step after funding; the
  `accountIndex()` view keeps the exact signature the deploy steps call.
- **Explorer returns proxy ABIs.** The predeploys are proxies
  (`implementation`/`upgradeToAndCall` only). The real ABIs live on the
  implementation contracts; `abis/*.abi.json` here are the implementation
  ABIs fetched from the explorer, and `src/interfaces/*` were generated
  from them with `cast interface`. One `cast interface` codegen bug was
  fixed by hand: it declared `CanonicalDomain` inside the interface where
  the file-level library could not see it, so the declaration was moved to
  file level. No function signature was changed.
- **`TxTypes.RouteType` is a user-defined value type** (`type RouteType is
  uint8`), not an enum — `Perps` is `RouteType.wrap(0)`.
- **The 0x0005 market-info payload is decoded into a struct**, not a
  13-way tuple destructure, to keep the compiler's stack shallow.

## Layout

- `src/LighterOrderManager.sol` — the contract
- `src/interfaces/` — predeploy interfaces generated from the fetched ABIs
- `abis/` — the fetched implementation ABIs (source of truth for the interfaces)
- `test/` — Foundry tests with predeploy mocks
- `foundry.toml` — solc 0.8.26, Cancun target
