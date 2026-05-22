import "@gen/MintlessSbtWallet.code"
import "errors"
import "fees-management"
import "jetton-utils"
import "merkle"
import "messages"
import "sharding"
import "storage"

contract MintlessSbtMinter {
    author: "@SoftwareMaestro"
    version: "1.0.1"
    description: "Mintless non-transferable SBT Jetton master with cumulative Merkle claims"
    storage: MinterStorage
    incomingMessages: AllowedMessageToMinter
}

type AllowedMessageToMinter =
    | ClaimMintless
    | MintlessClaimNotificationForMinter
    | BurnNotificationForMinter
    | RequestWalletAddress
    | UpdateMerkleRoot
    | ChangeMinterAdmin
    | DropMinterAdmin
    | ChangeMinterMetadata
    | TopUpTons

fun assertSenderIsAdmin(senderAddress: address, adminAddress: address?) {
    assert (adminAddress != null && senderAddress == adminAddress!) throw Errors.NotOwner;
}

fun assertClaimSender(senderAddress: address, ownerAddress: address): bool {
    if (senderAddress == ownerAddress) {
        return true;
    }

    val walletCode = mintlessSbtWalletCompiledCode();
    assert (
        senderAddress == calcAddressOfJettonWallet(ownerAddress, contract.getAddress(), walletCode)
    ) throw Errors.NotOwner;
    return false;
}

fun onInternalMessage(in: InMessage) {
    if (in.body.isEmpty()) {
        return;
    }

    val msg = lazy AllowedMessageToMinter.fromSlice(in.body);

    match (msg) {
        ClaimMintless => {
            assert (msg.ownerAddress.getWorkchain() == MY_WORKCHAIN) throw Errors.WrongWorkchain;
            val isDirectOwnerClaim = assertClaimSender(in.senderAddress, msg.ownerAddress);
            if (isDirectOwnerClaim) {
                checkAmountIsEnoughToClaim(in.valueCoins);
            }

            val storage = lazy MinterStorage.load();
            assert (storage.merkleVersion != 0) throw Errors.StaleMerkleRoot;

            val leaf = makeClaimLeaf(
                contract.getAddress(),
                storage.merkleVersion,
                msg.ownerAddress,
                msg.cumulativeAmount,
            );
            assert (
                verifyMerkleProof(leaf, storage.merkleRoot, msg.proof)
            ) throw Errors.InvalidProof;
            assert (msg.cumulativeAmount > 0) throw Errors.NothingToClaim;

            reserveToncoinsOnBalance(ton("0.01"), RESERVE_MODE_AT_MOST);

            val walletCode = mintlessSbtWalletCompiledCode();
            val claimMsg = createMessage({
                bounce: BounceMode.RichBounceOnlyRootCell,
                dest: calcDeployedJettonWallet(msg.ownerAddress, contract.getAddress(), walletCode),
                value: 0,
                body: MintlessClaimTransfer {
                    queryId: msg.queryId,
                    ownerAddress: msg.ownerAddress,
                    cumulativeAmount: msg.cumulativeAmount,
                },
            });
            claimMsg.send(
                SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE | SEND_MODE_BOUNCE_ON_ACTION_FAIL,
            );
        }

        MintlessClaimNotificationForMinter => {
            var storage = lazy MinterStorage.load();
            val walletCode = mintlessSbtWalletCompiledCode();
            assert (
                in.senderAddress ==
                calcAddressOfJettonWallet(
                    msg.ownerAddress,
                    contract.getAddress(),
                    walletCode,
                )
            ) throw Errors.NotValidWallet;
            assert (msg.cumulativeAmount > msg.previousClaimed) throw Errors.NothingToClaim;
            assert (
                msg.jettonAmount == msg.cumulativeAmount - msg.previousClaimed
            ) throw Errors.InvalidMessage;

            storage.totalSupply += msg.jettonAmount;
            storage.save();
        }

        BurnNotificationForMinter => {
            var storage = lazy MinterStorage.load();
            val walletCode = mintlessSbtWalletCompiledCode();
            assert (
                in.senderAddress ==
                calcAddressOfJettonWallet(
                    msg.burnInitiator,
                    contract.getAddress(),
                    walletCode,
                )
            ) throw Errors.NotValidWallet;
            assert (msg.jettonAmount > 0) throw Errors.InvalidMessage;
            assert (storage.totalSupply >= msg.jettonAmount) throw Errors.BalanceError;

            storage.totalSupply -= msg.jettonAmount;
            storage.save();

            if (msg.sendExcessesTo == null) {
                return;
            }

            val excessesMsg = createMessage({
                bounce: BounceMode.NoBounce,
                dest: msg.sendExcessesTo,
                value: 0,
                body: ReturnExcessesBack { queryId: msg.queryId },
            });
            excessesMsg.send(SEND_MODE_IGNORE_ERRORS | SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE);
        }

        RequestWalletAddress => {
            val ownerAddress: Cell<address>? = msg.includeOwnerAddress
                ? msg.ownerAddress.toCell()
                : null;

            var walletAddress: address? = null;
            if (msg.ownerAddress.getWorkchain() == MY_WORKCHAIN) {
                val walletCode = mintlessSbtWalletCompiledCode();
                walletAddress = calcAddressOfJettonWallet(
                    msg.ownerAddress,
                    contract.getAddress(),
                    walletCode,
                );
            }

            val respondMsg = createMessage({
                bounce: BounceMode.NoBounce,
                dest: in.senderAddress,
                value: 0,
                body: ResponseWalletAddress {
                    queryId: msg.queryId,
                    jettonWalletAddress: walletAddress,
                    ownerAddress,
                },
            });
            respondMsg.send(
                SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE | SEND_MODE_BOUNCE_ON_ACTION_FAIL,
            );
        }

        UpdateMerkleRoot => {
            var storage = lazy MinterStorage.load();
            assertSenderIsAdmin(in.senderAddress, storage.adminAddress);
            assert (msg.merkleVersion > storage.merkleVersion) throw Errors.StaleMerkleRoot;

            storage.merkleRoot = msg.merkleRoot;
            storage.merkleVersion = msg.merkleVersion;
            storage.merkleContent = msg.merkleContent;
            storage.save();
        }

        ChangeMinterAdmin => {
            var storage = lazy MinterStorage.load();
            assertSenderIsAdmin(in.senderAddress, storage.adminAddress);
            storage.adminAddress = msg.newAdminAddress;
            storage.save();
        }

        DropMinterAdmin => {
            var storage = lazy MinterStorage.load();
            assertSenderIsAdmin(in.senderAddress, storage.adminAddress);
            storage.adminAddress = null;
            storage.save();
        }

        ChangeMinterMetadata => {
            var storage = lazy MinterStorage.load();
            assertSenderIsAdmin(in.senderAddress, storage.adminAddress);
            storage.metadata = msg.newMetadata;
            storage.save();
        }

        TopUpTons => {
            // just accept tons
        }

        else => throw 0xFFFF,
    }
}

get fun get_jetton_data(): JettonDataReply {
    val storage = lazy MinterStorage.load();
    val walletCode = mintlessSbtWalletCompiledCode();

    return {
        totalSupply: storage.totalSupply,
        mintable: storage.adminAddress != null,
        adminAddress: storage.adminAddress,
        jettonContent: storage.metadata as Cell<OnchainMetadataReply>,
        jettonWalletCode: walletCode,
    };
}

get fun get_wallet_address(ownerAddress: address): address {
    val walletCode = mintlessSbtWalletCompiledCode();
    return calcAddressOfJettonWallet(ownerAddress, contract.getAddress(), walletCode);
}

get fun get_mintless_data(): MintlessDataReply {
    val storage = lazy MinterStorage.load();
    return {
        merkleRoot: storage.merkleRoot,
        merkleVersion: storage.merkleVersion,
        merkleContent: storage.merkleContent,
        adminAddress: storage.adminAddress,
    };
}
