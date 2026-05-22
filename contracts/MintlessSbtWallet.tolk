import "errors"
import "fees-management"
import "messages"
import "storage"

contract MintlessSbtWallet {
    author: "@SoftwareMaestro"
    version: "1.0.1"
    description: "Non-transferable SBT Jetton wallet"
    storage: WalletStorage
    incomingMessages: AllowedMessageToWallet
}

type AllowedMessageToWallet =
    | AskToTransfer
    | AskToBurn
    | InternalTransferStep
    | MintlessClaimTransfer
    | TopUpTons

type BounceOpToHandle = BurnNotificationForMinter

fun onBouncedMessage(in: InMessageBounced) {
    try {
        val rich = lazy RichBounceBody.fromSlice(in.bouncedBody);
        val claimMsg = lazy MintlessClaimNotificationForMinter.fromSlice(
            rich.originalBody.beginParse(),
        );

        var storage = lazy WalletStorage.load();
        assert (in.senderAddress == storage.minterAddress) throw Errors.NotValidWallet;
        assert (claimMsg.ownerAddress == storage.ownerAddress) throw Errors.NotOwner;
        assert (storage.claimedCumulative == claimMsg.cumulativeAmount) throw Errors.InvalidMessage;
        assert (storage.jettonBalance >= claimMsg.jettonAmount) throw Errors.BalanceError;

        storage.jettonBalance -= claimMsg.jettonAmount;
        storage.claimedCumulative = claimMsg.previousClaimed;
        storage.save();
        return;
    } catch (_) {}

    in.bouncedBody.skipBouncedPrefix();

    val msg = lazy BounceOpToHandle.fromSlice(in.bouncedBody);
    match (msg) {
        BurnNotificationForMinter => {
            var storage = lazy WalletStorage.load();
            assert (in.senderAddress == storage.minterAddress) throw Errors.NotValidWallet;
            storage.jettonBalance += msg.jettonAmount;
            storage.save();
        }
        else => {}
    }
}

fun onInternalMessage(in: InMessage) {
    if (in.body.isEmpty()) {
        return;
    }

    val msg = lazy AllowedMessageToWallet.fromSlice(in.body);

    match (msg) {
        MintlessClaimTransfer => {
            var storage = lazy WalletStorage.load();
            assert (in.senderAddress == storage.minterAddress) throw Errors.NotValidWallet;
            assert (msg.ownerAddress == storage.ownerAddress) throw Errors.NotOwner;
            assert (msg.cumulativeAmount > storage.claimedCumulative) throw Errors.NothingToClaim;

            val previousClaimed = storage.claimedCumulative;
            val delta = msg.cumulativeAmount - previousClaimed;
            storage.claimedCumulative = msg.cumulativeAmount;
            storage.jettonBalance += delta;
            storage.save();

            val notifyMinterMsg = createMessage({
                bounce: BounceMode.RichBounceOnlyRootCell,
                dest: storage.minterAddress,
                value: 0,
                body: MintlessClaimNotificationForMinter {
                    queryId: msg.queryId,
                    jettonAmount: delta,
                    ownerAddress: storage.ownerAddress,
                    previousClaimed,
                    cumulativeAmount: msg.cumulativeAmount,
                },
            });
            notifyMinterMsg.send(
                SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE | SEND_MODE_BOUNCE_ON_ACTION_FAIL,
            );
        }

        InternalTransferStep => {
            // A standard internal transfer body is accepted only from the minter, never from peer wallets.
            var storage = lazy WalletStorage.load();
            assert (in.senderAddress == storage.minterAddress) throw Errors.NotValidWallet;
            assert (msg.transferInitiator == null) throw Errors.TransferDisabled;
            storage.jettonBalance += msg.jettonAmount;
            storage.save();
        }

        AskToTransfer => {
            if (msg.customPayload != null) {
                checkAmountIsEnoughToClaim(in.valueCoins);

                val storage = lazy WalletStorage.load();
                assert (in.senderAddress == storage.ownerAddress) throw Errors.NotOwner;
                assert (
                    msg.transferRecipient == storage.ownerAddress
                ) throw Errors.TransferDisabled;
                assert (
                    msg.sendExcessesTo == null || msg.sendExcessesTo! == storage.ownerAddress
                ) throw Errors.TransferDisabled;
                assert (msg.forwardTonAmount == 0) throw Errors.TransferDisabled;

                val claimPayload = lazy MintlessClaimCustomPayload.fromSlice(
                    msg.customPayload!.beginParse(),
                );

                val claimMinterMsg = createMessage({
                    bounce: BounceMode.NoBounce,
                    dest: storage.minterAddress,
                    value: 0,
                    body: ClaimMintless {
                        queryId: msg.queryId,
                        ownerAddress: storage.ownerAddress,
                        cumulativeAmount: msg.jettonAmount,
                        proof: claimPayload.proof,
                    },
                });
                claimMinterMsg.send(
                    SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE | SEND_MODE_BOUNCE_ON_ACTION_FAIL,
                );
                return;
            }
            throw Errors.TransferDisabled;
        }

        AskToBurn => {
            checkAmountIsEnoughToBurn(in.valueCoins);

            var storage = lazy WalletStorage.load();
            assert (in.senderAddress == storage.ownerAddress) throw Errors.NotOwner;
            assert (msg.jettonAmount > 0) throw Errors.InvalidMessage;
            assert (storage.jettonBalance >= msg.jettonAmount) throw Errors.BalanceError;
            storage.jettonBalance -= msg.jettonAmount;
            storage.save();

            val notifyMinterMsg = createMessage({
                bounce: BounceMode.Only256BitsOfBody,
                dest: storage.minterAddress,
                value: 0,
                body: BurnNotificationForMinter {
                    queryId: msg.queryId,
                    jettonAmount: msg.jettonAmount,
                    burnInitiator: storage.ownerAddress,
                    sendExcessesTo: msg.sendExcessesTo,
                },
            });
            notifyMinterMsg.send(
                SEND_MODE_CARRY_ALL_REMAINING_MESSAGE_VALUE | SEND_MODE_BOUNCE_ON_ACTION_FAIL,
            );
        }

        TopUpTons => {
            // just accept tons
        }

        else => throw 0xFFFF,
    }
}

get fun get_wallet_data(): JettonWalletDataReply {
    val storage = lazy WalletStorage.load();

    return {
        jettonBalance: storage.jettonBalance,
        ownerAddress: storage.ownerAddress,
        minterAddress: storage.minterAddress,
        jettonWalletCode: contract.getCode(),
    };
}

get fun get_mintless_wallet_data(): MintlessWalletDataReply {
    val storage = lazy WalletStorage.load();

    return {
        jettonBalance: storage.jettonBalance,
        claimedCumulative: storage.claimedCumulative,
        ownerAddress: storage.ownerAddress,
        minterAddress: storage.minterAddress,
    };
}

get fun get_claimed_amount(): coins {
    val storage = lazy WalletStorage.load();
    return storage.claimedCumulative;
}
