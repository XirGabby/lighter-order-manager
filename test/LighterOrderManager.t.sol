// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Test} from "forge-std/Test.sol";
import {LighterOrderManager} from "../src/LighterOrderManager.sol";

/// @notice Stand-in for EvmToCoreEntrypoint. Records every call; deployed
/// code is etched onto the real predeploy address in setUp, so the manager
/// under test calls this mock through the real address.
contract MockEntrypoint {
    uint64 public nextReqId;

    struct CreateOrderCall {
        uint48 accountIndex;
        uint16 marketIndex;
        uint48 clientOrderIndex;
        uint8 orderType;
        uint8 timeInForce;
        uint64 orderExpiry;
        uint48 amount;
        uint32 price;
        bool isAsk;
        bool reduceOnly;
        uint32 triggerPrice;
    }

    CreateOrderCall public lastCreateOrder;
    uint256 public createOrderCount;
    uint48 public lastCancelAccount;
    uint64 public lastCancelOrderIndex;
    uint48 public lastCancelAllAccount;

    function createOrder(
        uint48 accountIndex,
        uint16 marketIndex,
        uint48 clientOrderIndex,
        uint8 orderType,
        uint8 timeInForce,
        uint64 orderExpiry,
        uint48 amount,
        uint32 price,
        bool isAsk,
        bool reduceOnly,
        uint32 triggerPrice
    ) external returns (uint64) {
        lastCreateOrder = CreateOrderCall({
            accountIndex: accountIndex,
            marketIndex: marketIndex,
            clientOrderIndex: clientOrderIndex,
            orderType: orderType,
            timeInForce: timeInForce,
            orderExpiry: orderExpiry,
            amount: amount,
            price: price,
            isAsk: isAsk,
            reduceOnly: reduceOnly,
            triggerPrice: triggerPrice
        });
        createOrderCount++;
        return ++nextReqId;
    }

    function cancelOrder(uint48 accountIndex, uint64 orderIndex) external returns (uint64) {
        lastCancelAccount = accountIndex;
        lastCancelOrderIndex = orderIndex;
        return ++nextReqId;
    }

    function cancelAllOrders(uint48 accountIndex) external returns (uint64) {
        lastCancelAllAccount = accountIndex;
        return ++nextReqId;
    }
}

/// @notice Stand-in for EvmInteropManager. Records sendToCore calls.
contract MockInterop {
    uint64 public nextReqId;
    uint32 public lastAssetIndex;
    address public lastTo;
    bool public lastIsL1Account;
    uint256 public lastAmount;
    uint8 public lastRouteType;

    function sendToCore(uint32 assetIndex, address to, bool isL1Account, uint256 amount, uint8 routeType)
        external
        payable
        returns (uint64)
    {
        lastAssetIndex = assetIndex;
        lastTo = to;
        lastIsL1Account = isL1Account;
        lastAmount = amount;
        lastRouteType = routeType;
        return ++nextReqId;
    }
}

/// @notice Stand-in for the devnet USDC token. Records approvals.
contract MockERC20 {
    address public lastSpender;
    uint256 public lastAmount;

    function approve(address spender, uint256 amount) external returns (bool) {
        lastSpender = spender;
        lastAmount = amount;
        return true;
    }
}

contract LighterOrderManagerTest is Test {
    address internal constant READ_CORE = 0x6600000000000000000000000000000000000000;
    address internal constant ENTRYPOINT = 0x6600000000000000000000000000000000000009;
    address internal constant INTEROP = 0x6600000000000000000000000000000000000001;
    address internal constant USDC = 0x10846f5B52bf7962FaBAC54EbBf981A03acdBE1a;

    uint64 internal constant ORDER_INDEX = (uint64(1) << 48) + 5; // Core-assigned index (>= 2^48)

    LighterOrderManager internal manager;
    address internal stranger = address(0xBEEF);

    function setUp() public {
        vm.clearMockedCalls();
        // Etch the mocks onto the real predeploy addresses.
        vm.etch(ENTRYPOINT, address(new MockEntrypoint()).code);
        vm.etch(INTEROP, address(new MockInterop()).code);
        vm.etch(USDC, address(new MockERC20()).code);
        manager = new LighterOrderManager();
    }

    // ---- helpers ----

    function _mockAccountIndex(uint48 idx) internal {
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0009), address(manager)),
            abi.encode(true, abi.encode(idx))
        );
    }

    function _mockAccountIndexNotFound() internal {
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0009), address(manager)),
            abi.encode(false, bytes(""))
        );
    }

    /// @notice Fund the mock Core account (index 42) so writes can run.
    function _syncAccount() internal {
        _mockAccountIndex(42);
        assertEq(manager.syncAccountIndex(), 42);
        assertEq(manager.cachedAccountIndex(), 42);
    }

    // ---- fundCore ----

    function testFundCoreSendsUsdcToCore() public {
        vm.expectEmit(false, false, false, true, address(manager));
        emit LighterOrderManager.Funded(1, 100_000_000);
        uint64 reqId = manager.fundCore(100_000_000);

        assertEq(reqId, 1);
        assertEq(MockERC20(USDC).lastSpender(), INTEROP);
        assertEq(MockERC20(USDC).lastAmount(), 100_000_000);
        assertEq(MockInterop(INTEROP).lastAssetIndex(), 3); // USDC
        assertEq(MockInterop(INTEROP).lastTo(), address(manager));
        assertEq(MockInterop(INTEROP).lastIsL1Account(), false);
        assertEq(MockInterop(INTEROP).lastAmount(), 100_000_000);
        assertEq(MockInterop(INTEROP).lastRouteType(), 0); // Perps
    }

    // ---- syncAccountIndex / accountIndex ----

    function testSyncAccountIndex() public {
        _mockAccountIndex(42);
        vm.expectEmit(false, false, false, true, address(manager));
        emit LighterOrderManager.AccountSynced(42);
        assertEq(manager.syncAccountIndex(), 42);
        assertEq(manager.cachedAccountIndex(), 42);
    }

    function testSyncAccountIndexRevertsWhenNotFound() public {
        _mockAccountIndexNotFound();
        vm.expectRevert(LighterOrderManager.NoCoreAccount.selector);
        manager.syncAccountIndex();
    }

    function testAccountIndexReadReturnsFoundFalse() public {
        _mockAccountIndexNotFound();
        (bool found, uint48 idx) = manager.accountIndex();
        assertFalse(found);
        assertEq(idx, 0);
    }

    // ---- placeBid: encoding + scaling math ----

    function testPlaceBidEncodesCreateOrder() public {
        vm.warp(1_800_000_000); // fixed block time so expiry is exact
        _syncAccount();

        uint64 reqId = manager.placeBid(100, 156500);
        assertEq(reqId, 1);

        (
            uint48 acct,
            uint16 mkt,
            uint48 coi,
            uint8 otype,
            uint8 tif,
            uint64 expiry,
            uint48 amt,
            uint32 price,
            bool isAsk,
            bool ro,
            uint32 tp
        ) = MockEntrypoint(ENTRYPOINT).lastCreateOrder();

        assertEq(acct, 42);
        assertEq(mkt, 0); // ETH perp
        assertEq(coi, 1); // first client order index
        assertEq(otype, 0); // limit
        assertEq(tif, 2); // post-only
        assertEq(expiry, 1_800_000_000 * 1000 + 3_600_000); // 1h out, ms
        assertEq(amt, 100);
        assertEq(price, 156500);
        assertFalse(isAsk); // bid
        assertFalse(ro);
        assertEq(tp, 0);

        // Second order increments the client order index.
        uint64 reqId2 = manager.placeBid(100, 156500);
        assertEq(reqId2, 2);
        assertEq(MockEntrypoint(ENTRYPOINT).createOrderCount(), 2);
        (,, uint48 coi2,,,,,,,,) = MockEntrypoint(ENTRYPOINT).lastCreateOrder();
        assertEq(coi2, 2);
    }

    /// @notice The plan's deploy-time sizing, as arithmetic the contract
    /// passes through unchanged: 0.01 ETH at size_decimals 4, $1,565.00 at
    /// price_decimals 2, quote value in USDC base units.
    function testScalingMath() public pure {
        // 0.01 ETH = 1e16 wei; one size step = 10^(18-4) = 1e14 wei.
        assertEq(uint256(0.01 ether) / 10 ** 14, uint256(100));
        // $1,565.00 at price_decimals 2 -> 156500.
        assertEq(uint256(1565_00), uint256(156500));
        // Quote value = amount * price * quoteMultiplier (ETH perp = 1):
        // $15.65 = 15,650,000 USDC base units (10^6 per USDC).
        assertEq(uint256(100) * 156500 * 1, uint256(15_650_000));
        // Above the market minimums (min_base 50, min_quote $10).
        assertGt(uint256(100), uint256(50));
        assertGt(uint256(15_650_000), uint256(10_000_000));
        // 5% below the 2026-11-28 mark $1,647.31, rounded to cents.
        assertEq(uint256(164731) * 95 / 100, uint256(156494)); // $1,564.94 -> deploy uses 156500 ($1,565.00)
    }

    function testPlaceBidRevertsWithoutAccount() public {
        vm.expectRevert(LighterOrderManager.NoCoreAccount.selector);
        manager.placeBid(100, 156500);
    }

    // ---- access control ----

    function testOnlyOwnerCanCallWrites() public {
        _syncAccount();
        vm.startPrank(stranger);
        vm.expectRevert(LighterOrderManager.NotOwner.selector);
        manager.fundCore(100_000_000);
        vm.expectRevert(LighterOrderManager.NotOwner.selector);
        manager.syncAccountIndex();
        vm.expectRevert(LighterOrderManager.NotOwner.selector);
        manager.placeBid(100, 156500);
        vm.expectRevert(LighterOrderManager.NotOwner.selector);
        manager.cancel(ORDER_INDEX);
        vm.expectRevert(LighterOrderManager.NotOwner.selector);
        manager.cancelAll();
        vm.stopPrank();
    }

    // ---- cancel / cancelAll ----

    function testCancelAndCancelAll() public {
        _syncAccount();

        uint64 reqId = manager.cancel(ORDER_INDEX);
        assertEq(reqId, 1);
        assertEq(MockEntrypoint(ENTRYPOINT).lastCancelAccount(), 42);
        assertEq(MockEntrypoint(ENTRYPOINT).lastCancelOrderIndex(), ORDER_INDEX);

        uint64 reqId2 = manager.cancelAll();
        assertEq(reqId2, 2);
        assertEq(MockEntrypoint(ENTRYPOINT).lastCancelAllAccount(), 42);
    }

    // ---- READ_CORE result decoding ----

    function testOrderResultDecoding() public {
        // Success: data is abi.encode(orderIndex).
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0000), uint64(7)),
            abi.encode(uint8(1), abi.encode(ORDER_INDEX))
        );
        (uint8 s1, uint64 oi1, uint32 e1) = manager.orderResult(7);
        assertEq(s1, 1);
        assertEq(oi1, ORDER_INDEX);
        assertEq(e1, 0);

        // Failure: data is abi.encode(errorCode), e.g. 6510 insufficient collateral.
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0000), uint64(8)),
            abi.encode(uint8(2), abi.encode(uint32(6510)))
        );
        (uint8 s2, uint64 oi2, uint32 e2) = manager.orderResult(8);
        assertEq(s2, 2);
        assertEq(oi2, 0);
        assertEq(e2, 6510);

        // Unprocessed: status 0, empty data.
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0000), uint64(9)),
            abi.encode(uint8(0), bytes(""))
        );
        (uint8 s3, uint64 oi3, uint32 e3) = manager.orderResult(9);
        assertEq(s3, 0);
        assertEq(oi3, 0);
        assertEq(e3, 0);
    }

    function testOrderStatusDecoding() public {
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x000A), ORDER_INDEX),
            abi.encode(true, abi.encode(uint8(2), uint48(0), uint48(100), uint32(156500), uint32(0)))
        );
        (bool found, uint8 status, uint48 filled, uint48 amt, uint32 price, uint32 tp) =
            manager.orderStatus(ORDER_INDEX);
        assertTrue(found);
        assertEq(status, 2); // open
        assertEq(filled, 0);
        assertEq(amt, 100);
        assertEq(price, 156500);
        assertEq(tp, 0);
    }

    function testCoreCollateralAndMarketInfo() public {
        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0001), address(manager), false),
            abi.encode(
                true,
                abi.encode(uint8(0), uint48(42), uint48(42), address(0), address(manager), int128(100_000_000))
            )
        );
        (bool found, int128 collateral) = manager.coreCollateral();
        assertTrue(found);
        assertEq(collateral, 100_000_000); // 100 USDC in base units

        vm.mockCall(
            READ_CORE,
            abi.encodePacked(uint16(0x0005), uint16(0)),
            abi.encode(
                true,
                abi.encode(
                    uint8(0),
                    uint32(0),
                    uint32(3),
                    uint32(500),
                    uint32(0),
                    uint64(50),
                    uint64(10_000_000),
                    uint32(0),
                    uint64(164731),
                    uint64(164731),
                    uint32(1),
                    int64(0),
                    uint64(0)
                )
            )
        );
        (bool mFound, uint64 mark, uint64 idxPrice, uint64 minBase, uint64 minQuote, uint32 mult) =
            manager.marketInfo();
        assertTrue(mFound);
        assertEq(mark, 164731); // $1,647.31 at price_decimals 2
        assertEq(idxPrice, 164731);
        assertEq(minBase, 50);
        assertEq(minQuote, 10_000_000); // $10 in base units
        assertEq(mult, 1);
    }
}
