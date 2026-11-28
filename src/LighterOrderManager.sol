// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {IEvmToCoreEntrypoint} from "./interfaces/IEvmToCoreEntrypoint.sol";
import {IEvmInteropManager, TxTypes as InteropTxTypes} from "./interfaces/IEvmInteropManager.sol";

/// @notice Minimal ERC-20 surface this contract needs (approve the interop
/// manager to pull USDC).
interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
}

/// @title LighterOrderManager
/// @notice Owns its own Lighter Core master account and manages one post-only
/// limit order on the ETH perpetual market of the Lighter EVM devnet
/// (chain 19529, RPC https://evm-rpc.devnet.lighterevm.axiom.xyz).
///
/// @dev Flow: fundCore() moves faucet USDC into Core (creating the contract's
/// Core master account on first transfer) -> syncAccountIndex() caches the
/// Core account index -> placeBid() submits a post-only limit bid ->
/// orderResult() / orderStatus() read the outcome back on-chain via the
/// READ_CORE precompile -> cancel() / cancelAll() close it.
///
/// Core writes are asynchronous: a successful EVM tx only proves the request
/// was *submitted*. The reqId it returns must be polled with orderResult()
/// from a later block (status 0 = unprocessed, 1 = success, 2 = failed).
///
/// Predeploy ABIs are taken from the devnet explorer's verified-contract
/// pages (implementation ABIs, fetched 2026-11-28) and generated with
/// `cast interface`; see src/interfaces/ and abis/.
contract LighterOrderManager {
    // ---- Predeploys & tokens (Lighter EVM devnet) ----
    address internal constant READ_CORE = 0x6600000000000000000000000000000000000000;
    IEvmToCoreEntrypoint internal constant ENTRYPOINT =
        IEvmToCoreEntrypoint(0x6600000000000000000000000000000000000009);
    IEvmInteropManager internal constant INTEROP =
        IEvmInteropManager(0x6600000000000000000000000000000000000001);
    address internal constant USDC = 0x10846f5B52bf7962FaBAC54EbBf981A03acdBE1a;

    /// @notice USDC asset index on Core (asset 3, 6 decimals, tickSize 1).
    uint32 public constant USDC_ASSET_INDEX = 3;
    /// @notice ETH perpetual market index on Core.
    uint16 public constant ETH_PERP_MARKET = 0;

    // ---- READ_CORE selectors (docs.lighter.xyz/evm/interop/reading-core-from-evm) ----
    uint16 internal constant READ_TX_STATUS = 0x0000;
    uint16 internal constant READ_ACCOUNT_INFO = 0x0001;
    uint16 internal constant READ_MARKET_INFO = 0x0005;
    uint16 internal constant READ_EVM_ACCOUNT_INDEX = 0x0009;
    uint16 internal constant READ_EVM_ORDER_STATUS = 0x000A;

    /// @notice Deployer; the only address that may trigger Core writes.
    /// Core treats the immediate EVM caller as the authority, so this
    /// access control is what stops anyone else spending this contract's
    /// Core account.
    address public immutable owner;

    /// @notice Core account index, cached after funding. 0 until
    /// syncAccountIndex() succeeds. (Named `cachedAccountIndex` rather than
    /// `accountIndex` because the plan's `accountIndex()` read function
    /// already uses that name — a state variable would collide with it.)
    uint48 public cachedAccountIndex;
    /// @notice Next client order index handed to createOrder. Starts at 1
    /// (0 omits the client order index); increments per order.
    uint48 public nextClientOrderIndex = 1;

    error NotOwner();
    error NoCoreAccount();
    error CoreReadFailed();

    /// @notice The 13-field payload of the READ_CORE 0x0005 market-info
    /// read, in the docs' field order.
    struct MarketInfoData {
        uint8 marketType;
        uint32 baseAssetId;
        uint32 quoteAssetId;
        uint32 takerFee;
        uint32 makerFee;
        uint64 minBaseAmount;
        uint64 minQuoteAmount;
        uint32 liquidationFee;
        uint64 indexPrice;
        uint64 markPrice;
        uint32 quoteMultiplier;
        int64 fundingRatePrefixSum;
        uint64 lastFundingRoundTimestamp;
    }

    event Funded(uint64 reqId, uint256 amount);
    event AccountSynced(uint48 accountIndex);
    event OrderPlaced(uint64 reqId, uint48 clientOrderIndex, uint48 amount, uint32 price);
    event OrderCancelled(uint64 reqId, uint64 orderIndex);
    event AllCancelled(uint64 reqId);

    constructor() {
        owner = msg.sender;
    }

    modifier onlyOwner() {
        if (msg.sender != owner) revert NotOwner();
        _;
    }

    /// @notice Approve the interop manager and send USDC to this contract's
    /// Core master account (Perps route). The first transfer creates the
    /// Core account. `usdcAmount` is in EVM smallest units (100 USDC =
    /// 100_000_000); USDC tickSize is 1, so 1 EVM unit = 1 Core base unit.
    /// @return reqId The Core write request id; poll orderResult(reqId).
    function fundCore(uint256 usdcAmount) external onlyOwner returns (uint64 reqId) {
        require(IERC20(USDC).approve(address(INTEROP), usdcAmount), "approve failed");
        reqId = INTEROP.sendToCore(
            USDC_ASSET_INDEX,
            address(this),
            false, // EVM-controlled account, not L1
            usdcAmount,
            InteropTxTypes.RouteType.wrap(0) // Perps
        );
        emit Funded(reqId, usdcAmount);
    }

    /// @notice Read this contract's Core account index from READ_CORE and
    /// cache it for placeBid()/cancel()/cancelAll(). Call after fundCore()
    /// has been processed by Core (a later block). Reverts if Core has no
    /// account for this contract yet.
    function syncAccountIndex() external onlyOwner returns (uint48 index) {
        (bool found, uint48 idx) = accountIndex();
        if (!found) revert NoCoreAccount();
        cachedAccountIndex = idx;
        emit AccountSynced(idx);
        return idx;
    }

    /// @notice Resolve this contract's Core master account index (READ_CORE
    /// selector 0x0009, input abi.encodePacked(uint16(0x0009), address)).
    /// @return found False when Core has no account for this contract yet.
    function accountIndex() public view returns (bool found, uint48 index) {
        (bool ok, bytes memory result) =
            READ_CORE.staticcall(abi.encodePacked(READ_EVM_ACCOUNT_INDEX, address(this)));
        if (!ok) revert CoreReadFailed();
        bytes memory data;
        (found, data) = abi.decode(result, (bool, bytes));
        if (found) index = abi.decode(data, (uint48));
    }

    /// @notice Read this contract's shared USDC collateral (READ_CORE
    /// selector 0x0001, input abi.encodePacked(uint16(0x0001), address,
    /// isL1Account=false)). Returns the collateral in Core USDC base units
    /// (10^6 per USDC).
    function coreCollateral() external view returns (bool found, int128 collateralBaseAmount) {
        (bool ok, bytes memory result) =
            READ_CORE.staticcall(abi.encodePacked(READ_ACCOUNT_INFO, address(this), false));
        if (!ok) revert CoreReadFailed();
        bytes memory data;
        (found, data) = abi.decode(result, (bool, bytes));
        if (found) {
            (,,,,, collateralBaseAmount) =
                abi.decode(data, (uint8, uint48, uint48, address, address, int128));
        }
    }

    /// @notice Read the ETH perp market config (READ_CORE selector 0x0005).
    /// markPrice / indexPrice are in market steps (price_decimals 2, so
    /// $1,647.31 reads as 164731). Use these at deploy time to size the
    /// order; the off-chain Core API is the cross-check.
    ///
    /// @dev The 13-field market payload is decoded into a struct (rather
    /// than a 13-way tuple destructure) to keep the compiler's stack shallow.
    function marketInfo()
        external
        view
        returns (
            bool found,
            uint64 markPrice,
            uint64 indexPrice,
            uint64 minBaseAmount,
            uint64 minQuoteAmount,
            uint32 quoteMultiplier
        )
    {
        (bool ok, bytes memory result) =
            READ_CORE.staticcall(abi.encodePacked(READ_MARKET_INFO, ETH_PERP_MARKET));
        if (!ok) revert CoreReadFailed();
        bytes memory data;
        (found, data) = abi.decode(result, (bool, bytes));
        if (found) {
            MarketInfoData memory m = abi.decode(data, (MarketInfoData));
            markPrice = m.markPrice;
            indexPrice = m.indexPrice;
            minBaseAmount = m.minBaseAmount;
            minQuoteAmount = m.minQuoteAmount;
            quoteMultiplier = m.quoteMultiplier;
        }
    }

    /// @notice Place a post-only limit bid on the ETH perp market.
    /// `amount` is size x 10^supported_size_decimals (size_decimals 4, so
    /// 0.01 ETH = 100); `price` is USD x 10^supported_price_decimals
    /// (price_decimals 2, so $1,565.00 = 156500). Expiry is 1 hour from the
    /// placing block. The bid is priced to rest, not fill.
    /// @return reqId The Core write request id; poll orderResult(reqId) for
    /// the Core-assigned orderIndex.
    function placeBid(uint48 amount, uint32 price) external onlyOwner returns (uint64 reqId) {
        uint48 acct = cachedAccountIndex;
        if (acct == 0) revert NoCoreAccount();
        uint48 clientOrderIndex = nextClientOrderIndex++;
        reqId = ENTRYPOINT.createOrder(
            acct,
            ETH_PERP_MARKET,
            clientOrderIndex,
            0, // limit
            2, // post-only
            uint64(block.timestamp * 1000 + 3_600_000), // 1h expiry, ms
            amount,
            price,
            false, // bid (not ask)
            false, // not reduce-only
            0 // no trigger price
        );
        emit OrderPlaced(reqId, clientOrderIndex, amount, price);
    }

    /// @notice Read the outcome of a submitted Core write (READ_CORE
    /// selector 0x0000). Status 0 = unprocessed, 1 = success (orderIndex
    /// set), 2 = failed (errorCode set, e.g. 6510 insufficient collateral).
    function orderResult(uint64 reqId)
        external
        view
        returns (uint8 status, uint64 orderIndex, uint32 errorCode)
    {
        (bool ok, bytes memory result) =
            READ_CORE.staticcall(abi.encodePacked(READ_TX_STATUS, reqId));
        if (!ok) revert CoreReadFailed();
        bytes memory data;
        (status, data) = abi.decode(result, (uint8, bytes));
        if (status == 1) {
            orderIndex = abi.decode(data, (uint64));
        } else if (status == 2) {
            errorCode = abi.decode(data, (uint32));
        }
    }

    /// @notice Read a Core order's live status (READ_CORE selector 0x000A).
    /// Status: 0 in-progress, 1 pending, 2 open, 3 filled, 4 canceled.
    /// `orderIndex` is the Core-assigned index from orderResult(), not the
    /// client order index.
    function orderStatus(uint64 orderIndex)
        external
        view
        returns (
            bool found,
            uint8 status,
            uint48 filledBaseAmount,
            uint48 amount,
            uint32 price,
            uint32 triggerPrice
        )
    {
        (bool ok, bytes memory result) =
            READ_CORE.staticcall(abi.encodePacked(READ_EVM_ORDER_STATUS, orderIndex));
        if (!ok) revert CoreReadFailed();
        bytes memory data;
        (found, data) = abi.decode(result, (bool, bytes));
        if (found) {
            (status, filledBaseAmount, amount, price, triggerPrice) =
                abi.decode(data, (uint8, uint48, uint48, uint32, uint32));
        }
    }

    /// @notice Cancel one order by its Core-assigned orderIndex.
    function cancel(uint64 orderIndex) external onlyOwner returns (uint64 reqId) {
        uint48 acct = cachedAccountIndex;
        if (acct == 0) revert NoCoreAccount();
        reqId = ENTRYPOINT.cancelOrder(acct, orderIndex);
        emit OrderCancelled(reqId, orderIndex);
    }

    /// @notice Cancel all open orders for this contract's Core account.
    function cancelAll() external onlyOwner returns (uint64 reqId) {
        uint48 acct = cachedAccountIndex;
        if (acct == 0) revert NoCoreAccount();
        reqId = ENTRYPOINT.cancelAllOrders(acct);
        emit AllCancelled(reqId);
    }
}
