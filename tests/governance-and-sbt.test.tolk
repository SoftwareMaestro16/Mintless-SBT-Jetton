import "@acton/emulation/network"
import "@acton/emulation/testing"
import "@acton/testing/expect"

import "@contracts/errors"
import "@contracts/merkle"
import "@contracts/messages"
import "@wrappers/MintlessSbtMinter.gen"
import "@wrappers/MintlessSbtWallet.gen"

import "test-utils"

get fun `test wallet: transfer opcode is permanently disabled`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val res = wallet.sendAskToTransfer(
        alice.address,
        0,
        10,
        bob.address,
        alice.address,
        null,
        0,
        inlineEmptyPayload(),
        { value: ton("0.4") },
    );
    expect(res).toHaveFailedTx<AskToTransfer>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.TransferDisabled,
    });

    expect(wallet.getWalletData().jettonBalance).toEqual(100);
}

get fun `test wallet: owner can burn and outsider cannot burn`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val outsider = wallet.sendAskToBurn(
        bob.address,
        0,
        10,
        bob.address,
        null,
        { value: BURN_MSG_VALUE },
    );
    expect(outsider).toHaveFailedTx<AskToBurn>({
        from: bob.address,
        to: wallet.address,
        exitCode: Errors.NotOwner,
    });

    val owner = wallet.sendAskToBurn(
        alice.address,
        0,
        10,
        alice.address,
        null,
        { value: BURN_MSG_VALUE },
    );
    expect(owner).toHaveSuccessfulTx<AskToBurn>({ from: alice.address, to: wallet.address });
    expect(wallet.getWalletData().jettonBalance).toEqual(90);
    expect(minter.getJettonData().totalSupply).toEqual(90);
}

get fun `test wallet: burn value below 0_01 TON is rejected`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val res = wallet.sendAskToBurn(
        alice.address,
        0,
        10,
        alice.address,
        null,
        { value: LOW_BURN_MSG_VALUE },
    );
    expect(res).toHaveFailedTx<AskToBurn>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.NotEnoughGas,
    });
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
}

get fun `test wallet: zero burn is rejected`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val res = wallet.sendAskToBurn(
        alice.address,
        0,
        0,
        alice.address,
        null,
        { value: BURN_MSG_VALUE },
    );
    expect(res).toHaveFailedTx<AskToBurn>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.InvalidMessage,
    });
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test wallet: outsider cannot credit balance with internal transfer`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val res = wallet.sendInternalTransferStep(
        bob.address,
        0,
        50,
        null,
        bob.address,
        0,
        inlineEmptyPayload(),
        { value: ton("0.05") },
    );
    expect(res).toHaveFailedTx<InternalTransferStep>({
        from: bob.address,
        to: wallet.address,
        exitCode: Errors.NotValidWallet,
    });
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
}

get fun `test wallet: forged burn bounce cannot inflate balance`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val forgedBounce = createMessage({
        bounce: false,
        value: ton("0.1"),
        dest: wallet.address,
        body: BurnNotificationForMinter {
            queryId: 0,
            jettonAmount: 50,
            burnInitiator: alice.address,
            sendExcessesTo: null,
        },
    }).bounced();
    testing.processSingleTraceStep(bob.address, forgedBounce);

    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test minter: forged burn notification cannot reduce supply`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val forged = minter.sendBurnNotificationForMinter(
        bob.address,
        0,
        25,
        alice.address,
        bob.address,
        { value: ton("0.2") },
    );
    expect(forged).toHaveFailedTx<BurnNotificationForMinter>({
        from: bob.address,
        to: minter.address,
        exitCode: Errors.NotValidWallet,
    });
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test minter: valid wallet cannot underflow total supply`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val forgedOverburn = minter.sendBurnNotificationForMinter(
        wallet.address,
        0,
        101,
        alice.address,
        alice.address,
        { value: ton("0.2") },
    );
    expect(forgedOverburn).toHaveFailedTx<BurnNotificationForMinter>({
        from: wallet.address,
        to: minter.address,
        exitCode: Errors.BalanceError,
    });
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test governance: only admin can update root metadata and admin`() {
    val (minter, admin, alice, bob) = deployMinter();
    val root = makeClaimLeaf(minter.address, 1, alice.address, 100);

    val outsiderUpdate = minter.sendUpdateMerkleRoot(
        bob.address,
        0,
        root,
        1,
        emptyContentCell(),
        { value: ton("0.2") },
    );
    expect(outsiderUpdate).toHaveFailedTx<UpdateMerkleRoot>({
        from: bob.address,
        to: minter.address,
        exitCode: Errors.NotOwner,
    });

    val adminUpdate = minter.sendUpdateMerkleRoot(
        admin.address,
        0,
        root,
        1,
        emptyContentCell(),
        { value: ton("0.2") },
    );
    expect(adminUpdate).toHaveSuccessfulTx<UpdateMerkleRoot>({
        from: admin.address,
        to: minter.address,
    });

    val metadata = minter.sendChangeMinterMetadata(
        admin.address,
        0,
        buildTestMetadata("Updated", "UPD"),
        { value: ton("0.2") },
    );
    expect(metadata).toHaveSuccessfulTx<ChangeMinterMetadata>({
        from: admin.address,
        to: minter.address,
    });

    val changeAdmin = minter.sendChangeMinterAdmin(
        admin.address,
        0,
        bob.address,
        { value: ton("0.2") },
    );
    expect(changeAdmin).toHaveSuccessfulTx<ChangeMinterAdmin>({
        from: admin.address,
        to: minter.address,
    });

    val secondRoot = makeClaimLeaf(minter.address, 2, alice.address, 200);
    expect(
        minter.sendUpdateMerkleRoot(
            admin.address,
            0,
            secondRoot,
            2,
            emptyContentCell(),
            { value: ton("0.2") },
        ),
    ).toHaveFailedTx<UpdateMerkleRoot>({
        from: admin.address,
        to: minter.address,
        exitCode: Errors.NotOwner,
    });
    expect(
        minter.sendUpdateMerkleRoot(
            bob.address,
            0,
            secondRoot,
            2,
            emptyContentCell(),
            { value: ton("0.2") },
        ),
    ).toHaveSuccessfulTx<UpdateMerkleRoot>({
        from: bob.address,
        to: minter.address,
    });
}

get fun `test governance: dropping admin makes token permanently mintless`() {
    val (minter, admin, alice, _) = deployMinter();
    val dataBefore = minter.getJettonData();
    expect(dataBefore.mintable).toEqual(true);

    val drop = minter.sendDropMinterAdmin(admin.address, 0, { value: ton("0.2") });
    expect(drop).toHaveSuccessfulTx<DropMinterAdmin>({ from: admin.address, to: minter.address });
    expect(minter.getJettonData().mintable).toEqual(false);
    expect(minter.getMintlessData().adminAddress).toEqual(null);

    val root = makeClaimLeaf(minter.address, 1, alice.address, 100);
    val updateAfterDrop = minter.sendUpdateMerkleRoot(
        admin.address,
        0,
        root,
        1,
        emptyContentCell(),
        { value: ton("0.2") },
    );
    expect(updateAfterDrop).toHaveFailedTx<UpdateMerkleRoot>({
        from: admin.address,
        to: minter.address,
        exitCode: Errors.NotOwner,
    });
}
