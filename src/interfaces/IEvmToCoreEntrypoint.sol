// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

library TxTypes {
    type RouteType is uint8;
}

interface IEvmToCoreEntrypoint {
    struct Order {
        address sender;
        uint48 accountIndex;
        uint16 marketIndex;
        uint8 orderType;
        uint8 timeInForce;
        bool isAsk;
        bool reduceOnly;
        uint48 clientOrderIndex;
        uint64 orderExpiry;
    }

    error EvmToCoreEntrypoint_CallerNotAuthorized();
    error EvmToCoreEntrypoint_CoreReadFailed();
    error EvmToCoreEntrypoint_InvalidAccountIndex();
    error EvmToCoreEntrypoint_InvalidAmount();
    error EvmToCoreEntrypoint_InvalidApiKeyIndex();
    error EvmToCoreEntrypoint_InvalidAssetIndex();
    error EvmToCoreEntrypoint_InvalidCreateOrderParameters();
    error EvmToCoreEntrypoint_InvalidEvmToken();
    error EvmToCoreEntrypoint_InvalidMarketIndex();
    error EvmToCoreEntrypoint_InvalidOrderIndex();
    error EvmToCoreEntrypoint_InvalidPubKey();
    error EvmToCoreEntrypoint_InvalidRecipient();
    error EvmToCoreEntrypoint_InvalidShareAmount();
    error EvmToCoreEntrypoint_L1AccountDoesNotExist();
    error EvmToCoreEntrypoint_ReentrantCall();
    error EvmToCoreEntrypoint_UnknownOrder();

    function EVM_TO_CORE_MESSENGER() external view returns (address);
    function INTEROP_WRITE_STREAM_EXPIRATION() external view returns (uint256);
    function MAX_ACCOUNT_INDEX() external view returns (uint48);
    function MAX_API_KEY_INDEX() external view returns (uint8);
    function MAX_ASSET_INDEX() external view returns (uint32);
    function MAX_BATCH_DEPOSIT_LENGTH() external view returns (uint64);
    function MAX_DEPOSIT_CAP_TICKS() external view returns (uint64);
    function MAX_L1_ACCOUNT_INDEX() external view returns (uint48);
    function MAX_MASTER_ACCOUNT_INDEX() external view returns (uint48);
    function MAX_ORDER_BASE_AMOUNT() external view returns (uint48);
    function MAX_ORDER_PRICE() external view returns (uint32);
    function MAX_ORDER_QUOTE_AMOUNT() external view returns (uint48);
    function MAX_PERPS_MARKET_INDEX() external view returns (uint16);
    function MAX_POOL_SHARES_TO_MINT_OR_BURN() external view returns (uint64);
    function MAX_SPOT_MARKET_INDEX() external view returns (uint16);
    function MAX_STAKING_SHARES_TO_MINT_OR_BURN() external view returns (uint64);
    function MAX_TICK_SIZE() external view returns (uint128);
    function MAX_WITHDRAWAL_BASE_AMOUNT() external view returns (uint64);
    function MIN_ASSET_INDEX() external view returns (uint32);
    function MIN_ORDER_PRICE() external view returns (uint32);
    function MIN_POOL_SHARES_TO_MINT_OR_BURN() external view returns (uint64);
    function MIN_SPOT_MARKET_INDEX() external view returns (uint16);
    function MIN_STAKING_SHARES_TO_MINT_OR_BURN() external view returns (uint64);
    function NATIVE_ASSET_INDEX() external view returns (uint32);
    function NIL_ACCOUNT_INDEX() external view returns (uint48);
    function PRIORITY_EXPIRATION() external view returns (uint256);
    function USDC_ASSET_INDEX() external view returns (uint32);
    function burnShares(uint48 accountIndex, uint48 publicPoolIndex, uint64 shareAmount) external returns (uint64 reqId);
    function cancelAllOrders(uint48 accountIndex) external returns (uint64 reqId);
    function cancelOrder(uint48 accountIndex, uint64 orderIndex) external returns (uint64 reqId);
    function changePubKey(uint48 accountIndex, uint8 apiKeyIndex, bytes memory pubKey) external returns (uint64 reqId);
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
    ) external returns (uint64 reqId);
    function finalizeEvmLink(uint32 assetIndex, address evmToken) external returns (uint64 reqId);
    function getOrderMetadata(uint64 reqId) external view returns (Order memory order);
    function isRegistered(address account) external view returns (bool);
    function registerSendToCore(
        address sender,
        uint32 assetIndex,
        address to,
        bool isL1Account,
        TxTypes.RouteType routeType,
        uint64 baseAmount
    ) external returns (uint64 reqId);
    function registerSendToEvm(
        address sender,
        uint48 accountIndex,
        uint32 assetIndex,
        address evmRecipient,
        TxTypes.RouteType routeType,
        uint64 baseAmount
    ) external returns (uint64 reqId);
    function withdrawToL1Address(
        uint48 accountIndex,
        uint32 assetIndex,
        address l1Recipient,
        TxTypes.RouteType routeType,
        uint64 baseAmount
    ) external returns (uint64 reqId);
}
