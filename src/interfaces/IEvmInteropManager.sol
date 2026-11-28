// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.26;

// NOTE: `cast interface` generated this file with `CanonicalDomain`
// declared inside the interface, where the file-level library above cannot
// see it. The declaration was moved to file level; no signature changed.
type CanonicalDomain is uint8;

library EvmInteropManager {
    struct CoreAssetEvmConfig {
        CanonicalDomain canonicalDomain;
        address evmToken;
        address evmGateway;
        uint128 tickSize;
    }
}

library TxTypes {
    type RouteType is uint8;
}

interface IEvmInteropManager {

    error EvmInteropManager_AlreadyLinked();
    error EvmInteropManager_AssetNotRegisteredOnCore();
    error EvmInteropManager_CallerNotAuthorized();
    error EvmInteropManager_CoreReadFailed();
    error EvmInteropManager_EthNotSupported();
    error EvmInteropManager_EvmGatewayAlreadySet();
    error EvmInteropManager_EvmTokenAlreadyRegistered();
    error EvmInteropManager_EvmTokenNotLinked();
    error EvmInteropManager_EvmTokenNotLinkedOnCore();
    error EvmInteropManager_GatewayPairMismatch();
    error EvmInteropManager_ReentrantCall();
    error TokenInteropLib_AmountMismatch();
    error TokenInteropLib_AssetNotActive();
    error TokenInteropLib_InsufficientMsgValue();
    error TokenInteropLib_InvalidDepositAmount();
    error TokenInteropLib_RecipientAddressInvalid();

    event EvmNativeGatewayFinalized(uint32 indexed assetIndex, address indexed evmEscrowGateway);
    event EvmNativeTokenLinked(uint32 indexed assetIndex, address indexed evmToken);
    event Initialized(uint8 version);
    event L1AccountRefundReceived(uint32 indexed assetIndex, address indexed l1Address, uint128 baseAmount);
    event L1NativeGatewaySet(uint32 indexed assetIndex, address indexed evmGateway, address evmToken);
    event ReceivedFromCore(uint32 indexed assetIndex, address indexed to, uint256 amount);
    event SentToCore(
        uint32 indexed assetIndex, address indexed from, address indexed to, bool isL1Account, uint256 amount
    );
    event SentToEvm(uint32 indexed assetIndex, address indexed from, address indexed evmRecipient, uint64 baseAmount);
    event TokenInfoSent(address indexed evmToken);

    function DEFAULT_L1_MINT_GATEWAY() external view returns (address);
    function EVM_TO_CORE_ENTRYPOINT() external view returns (address);
    function EVM_TO_L1_MESSENGER() external view returns (address);
    function INTEROP_WRITE_STREAM_EXPIRATION() external view returns (uint256);
    function L1_INTEROP_MANAGER() external view returns (address);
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
    function evmTokenToAssetIndex(address token) external view returns (uint32);
    function getAssetConfig(uint32 assetIndex) external view returns (EvmInteropManager.CoreAssetEvmConfig memory);
    function initialize() external;
    function isActiveOnCore(uint32 assetIndex) external view returns (bool, address);
    function isActiveOnCoreAndLinked(uint32 assetIndex) external view returns (bool);
    function onEvmNativeGatewaySelection(
        uint32 assetIndex,
        address evmEscrowGateway,
        address l1MintGateway,
        address expectedL1Wrapper
    ) external;
    function onL1NativeGatewaySelection(
        uint32 assetIndex,
        address evmGateway,
        address l1Gateway,
        address expectedEvmWrapper,
        bytes memory metadata
    ) external;
    function onLinkEvmNativeToken(uint32 assetIndex, address evmToken, bytes memory metadata) external;
    function receiveFromCore(uint32 assetIndex, address to, uint128 baseAmount) external;
    function receiveL1AccountRefund(address l1Address, uint32 assetIndex, uint128 baseAmount) external;
    function sendToCore(uint32 _assetIndex, address to, bool isL1Account, uint256 amount, TxTypes.RouteType routeType)
        external
        payable
        returns (uint64 reqId);
    function sendToCoreWithPermit(
        uint32 _assetIndex,
        address to,
        bool isL1Account,
        uint256 amount,
        TxTypes.RouteType routeType,
        uint256 deadline,
        uint8 v,
        bytes32 r,
        bytes32 s
    ) external returns (uint64 reqId);
    function sendToEvm(
        uint48 accountIndex,
        uint32 assetIndex,
        address evmRecipient,
        TxTypes.RouteType routeType,
        uint64 baseAmount
    ) external returns (uint64 reqId);
    function sendTokenInfo(address evmToken) external;
    function setDefaultMintGatewayTokenImplementation(address newImpl) external;
}
