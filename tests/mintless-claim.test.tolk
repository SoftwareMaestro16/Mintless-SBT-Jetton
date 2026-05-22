import "@acton/emulation/network"
import "@acton/emulation/testing"
import "@acton/testing/expect"
import "@acton/types/transaction"

import "@contracts/errors"
import "@contracts/merkle"
import "@contracts/messages"
import "@contracts/storage"
import "@wrappers/MintlessSbtMinter.gen"

import "@wrappers/MintlessSbtWallet.gen"
import "test-utils"

get fun `test claim: valid proof deploys wallet and mints balance`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);

    val res = claim(minter, alice, alice.address, 100, emptyProof());
    expect(res).toHaveSuccessfulTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
    });

    val wallet = walletOf(minter, alice.address);
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(wallet.getClaimedAmount()).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test claim: same cumulative proof cannot mint twice`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);

    expect(
        claim(minter, alice, alice.address, 100, emptyProof()),
    ).toHaveSuccessfulTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
    });

    val repeatClaim = claim(minter, alice, alice.address, 100, emptyProof());
    val wallet = walletOf(minter, alice.address);
    expect(repeatClaim).toHaveFailedTx<MintlessClaimTransfer>({
        from: minter.address,
        to: wallet.address,
        exitCode: Errors.NothingToClaim,
    });
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(wallet.getClaimedAmount()).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test claim: later cumulative root mints only the delta`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    updateSingleLeafRoot(minter, admin, 2, alice.address, 175);
    val secondClaim = claim(minter, alice, alice.address, 175, emptyProof());
    expect(secondClaim).toHaveSuccessfulTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
    });

    val wallet = walletOf(minter, alice.address);
    expect(wallet.getWalletData().jettonBalance).toEqual(175);
    expect(wallet.getClaimedAmount()).toEqual(175);
    expect(minter.getJettonData().totalSupply).toEqual(175);
}

get fun `test claim: standard transfer custom_payload can trigger claim`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    updateSingleLeafRoot(minter, admin, 2, alice.address, 175);
    val wallet = walletOf(minter, alice.address);
    val res = wallet.sendAskToTransfer(
        alice.address,
        0,
        175,
        alice.address,
        alice.address,
        MintlessClaimCustomPayload { proof: emptyProof() }.toCell(),
        0,
        inlineEmptyPayload(),
        { value: CLAIM_MSG_VALUE },
    );
    expect(res).toHaveSuccessfulTx<AskToTransfer>({ from: alice.address, to: wallet.address });

    expect(wallet.getWalletData().jettonBalance).toEqual(175);
    expect(wallet.getClaimedAmount()).toEqual(175);
    expect(minter.getJettonData().totalSupply).toEqual(175);
}

get fun `test claim: custom_payload path remains strict self claim only`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    updateSingleLeafRoot(minter, admin, 2, alice.address, 175);
    val wallet = walletOf(minter, alice.address);
    val payload = MintlessClaimCustomPayload { proof: emptyProof() }.toCell();

    expect(
        wallet.sendAskToTransfer(
            bob.address,
            0,
            175,
            alice.address,
            alice.address,
            payload,
            0,
            inlineEmptyPayload(),
            { value: CLAIM_MSG_VALUE },
        ),
    ).toHaveFailedTx<AskToTransfer>({
        from: bob.address,
        to: wallet.address,
        exitCode: Errors.NotOwner,
    });

    expect(
        wallet.sendAskToTransfer(
            alice.address,
            0,
            175,
            bob.address,
            alice.address,
            payload,
            0,
            inlineEmptyPayload(),
            { value: CLAIM_MSG_VALUE },
        ),
    ).toHaveFailedTx<AskToTransfer>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.TransferDisabled,
    });

    expect(
        wallet.sendAskToTransfer(
            alice.address,
            0,
            175,
            alice.address,
            bob.address,
            payload,
            0,
            inlineEmptyPayload(),
            { value: CLAIM_MSG_VALUE },
        ),
    ).toHaveFailedTx<AskToTransfer>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.TransferDisabled,
    });

    expect(
        wallet.sendAskToTransfer(
            alice.address,
            0,
            175,
            alice.address,
            alice.address,
            payload,
            1,
            inlineEmptyPayload(),
            { value: CLAIM_MSG_VALUE },
        ),
    ).toHaveFailedTx<AskToTransfer>({
        from: alice.address,
        to: wallet.address,
        exitCode: Errors.TransferDisabled,
    });

    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(wallet.getClaimedAmount()).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test claim: invalid proof is rejected`() {
    val (minter, admin, alice, bob) = deployMinter();
    val aliceLeaf = makeClaimLeaf(minter.address, 1, alice.address, 100);
    val bobLeaf = makeClaimLeaf(minter.address, 1, bob.address, 200);
    val root = hashMerklePair(aliceLeaf, bobLeaf);

    expect(
        minter.sendUpdateMerkleRoot(
            admin.address,
            0,
            root,
            1,
            emptyContentCell(),
            { value: ton("0.2") },
        ),
    ).toHaveSuccessfulTx<UpdateMerkleRoot>({ from: admin.address, to: minter.address });

    val bad = claim(minter, alice, alice.address, 100, emptyProof());
    expect(bad).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.InvalidProof,
    });

    val shortProof = beginCell().storeUint(1, 1).endCell();
    expect(
        claim(minter, alice, alice.address, 100, shortProof),
    ).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.InvalidProof,
    });

    val refOnlyProof = beginCell().storeRef(emptyContentCell()).endCell();
    expect(
        claim(minter, alice, alice.address, 100, refOnlyProof),
    ).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.InvalidProof,
    });

    val proofWithExtraRef = beginCell()
        .storeUint(bobLeaf, 256)
        .storeUint(1, 1)
        .storeRef(emptyContentCell())
        .storeRef(emptyContentCell())
        .endCell();
    val malformed = claim(minter, alice, alice.address, 100, proofWithExtraRef);
    expect(malformed).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.InvalidProof,
    });

    val good = claim(minter, alice, alice.address, 100, proofNode(bobLeaf, true));
    expect(good).toHaveSuccessfulTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
    });
}

get fun `test claim: old root proof cannot be replayed after version update`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    updateSingleLeafRoot(minter, admin, 2, alice.address, 175);
    expect(
        claim(minter, alice, alice.address, 100, emptyProof()),
    ).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.InvalidProof,
    });

    val wallet = walletOf(minter, alice.address);
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(wallet.getClaimedAmount()).toEqual(100);
    expect(minter.getJettonData().totalSupply).toEqual(100);
}

get fun `test claim: zero cumulative amount is never mintable`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 0);

    expect(
        claim(minter, alice, alice.address, 0, emptyProof()),
    ).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.NothingToClaim,
    });
    expect(minter.getJettonData().totalSupply).toEqual(0);
}

get fun `test claim: value below 0_01 TON is rejected`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);

    val res = minter.sendClaimMintless(
        alice.address,
        0,
        alice.address,
        100,
        emptyProof(),
        { value: LOW_CLAIM_MSG_VALUE },
    );
    expect(res).toHaveFailedTx<ClaimMintless>({
        from: alice.address,
        to: minter.address,
        exitCode: Errors.NotEnoughGas,
    });
}

get fun `test claim: sender must be owner`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);

    val res = minter.sendClaimMintless(
        bob.address,
        0,
        alice.address,
        100,
        emptyProof(),
        { value: CLAIM_MSG_VALUE },
    );
    expect(res).toHaveFailedTx<ClaimMintless>({
        from: bob.address,
        to: minter.address,
        exitCode: Errors.NotOwner,
    });
    expect(minter.getJettonData().totalSupply).toEqual(0);
}

get fun `test claim: forged wallet notification cannot inflate master supply`() {
    val (minter, admin, alice, bob) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);

    val forged = minter.sendMintlessClaimNotificationForMinter(
        bob.address,
        0,
        100,
        alice.address,
        0,
        100,
        { value: ton("0.2") },
    );
    expect(forged).toHaveFailedTx<MintlessClaimNotificationForMinter>({
        from: bob.address,
        to: minter.address,
        exitCode: Errors.NotValidWallet,
    });
    expect(minter.getJettonData().totalSupply).toEqual(0);
}

get fun `test claim: burn does not reopen already claimed entitlement`() {
    val (minter, admin, alice, _) = deployMinter();
    updateSingleLeafRoot(minter, admin, 1, alice.address, 100);
    expect(claim(minter, alice, alice.address, 100, emptyProof())).toHaveAllSuccessfulTxs();

    val wallet = walletOf(minter, alice.address);
    val burn = wallet.sendAskToBurn(
        alice.address,
        0,
        40,
        alice.address,
        null,
        { value: BURN_MSG_VALUE },
    );
    expect(burn).toHaveSuccessfulTx<AskToBurn>({ from: alice.address, to: wallet.address });

    expect(wallet.getWalletData().jettonBalance).toEqual(60);
    expect(minter.getJettonData().totalSupply).toEqual(60);

    val repeatClaim = claim(minter, alice, alice.address, 100, emptyProof());
    expect(repeatClaim).toHaveFailedTx<MintlessClaimTransfer>({
        from: minter.address,
        to: wallet.address,
        exitCode: Errors.NothingToClaim,
    });
    expect(wallet.getWalletData().jettonBalance).toEqual(60);
    expect(wallet.getClaimedAmount()).toEqual(100);
}

get fun `test claim: notification rich bounce restores wallet state`() {
    val admin = testing.treasury("bounce-admin");
    val alice = testing.treasury("bounce-alice");

    val minter = MintlessSbtMinter.fromStorage({
        totalSupply: 100,
        adminAddress: admin.address,
        metadata: buildTestMetadata(),
        merkleRoot: 0,
        merkleVersion: 1,
        merkleContent: emptyContentCell(),
    });
    expect(minter.deploy(admin.address, { value: DEPLOY_MSG_VALUE })).toHaveSuccessfulDeploy({
        to: minter.address,
    });

    val wallet = walletWithState(minter, alice.address, 150, 150);
    expect(wallet.deploy(admin.address, { value: ton("0.05") })).toHaveSuccessfulDeploy();

    val body = MintlessClaimNotificationForMinter {
        queryId: 0,
        jettonAmount: 50,
        ownerAddress: alice.address,
        previousClaimed: 100,
        cumulativeAmount: 150,
    };
    val rich = RichBounceBody {
        originalBody: body.toCell(),
        originalInfo: RichBounceOriginalMsgInfo {
            valueCoins: 0,
            valueExtra: [],
            createdLt: 0,
            createdAt: 0,
        }.toCell(),
        bouncedByPhase: 1,
        exitCode: 42,
        computePhase: null,
    };
    val bouncedMsg = createMessage({
        bounce: false,
        value: ton("0.1"),
        dest: wallet.address,
        body: rich,
    }).bounced();

    val result = testing.processSingleTraceStep(minter.address, bouncedMsg);
    expect(result.tx.load().getAccountAddress()).toEqual(wallet.address);

    expect(minter.getJettonData().totalSupply).toEqual(100);
    expect(wallet.getWalletData().jettonBalance).toEqual(100);
    expect(wallet.getClaimedAmount()).toEqual(100);
}

get fun `test claim: forged rich bounce cannot reduce wallet state`() {
    val admin = testing.treasury("forged-bounce-admin");
    val alice = testing.treasury("forged-bounce-alice");
    val bob = testing.treasury("forged-bounce-bob");

    val minter = MintlessSbtMinter.fromStorage({
        totalSupply: 100,
        adminAddress: admin.address,
        metadata: buildTestMetadata(),
        merkleRoot: 0,
        merkleVersion: 1,
        merkleContent: emptyContentCell(),
    });
    expect(minter.deploy(admin.address, { value: DEPLOY_MSG_VALUE })).toHaveSuccessfulDeploy({
        to: minter.address,
    });

    val wallet = walletWithState(minter, alice.address, 150, 150);
    expect(wallet.deploy(admin.address, { value: ton("0.05") })).toHaveSuccessfulDeploy();

    val body = MintlessClaimNotificationForMinter {
        queryId: 0,
        jettonAmount: 50,
        ownerAddress: alice.address,
        previousClaimed: 100,
        cumulativeAmount: 150,
    };
    val rich = RichBounceBody {
        originalBody: body.toCell(),
        originalInfo: RichBounceOriginalMsgInfo {
            valueCoins: 0,
            valueExtra: [],
            createdLt: 0,
            createdAt: 0,
        }.toCell(),
        bouncedByPhase: 1,
        exitCode: 42,
        computePhase: null,
    };
    val bouncedMsg = createMessage({
        bounce: false,
        value: ton("0.1"),
        dest: wallet.address,
        body: rich,
    }).bounced();

    testing.processSingleTraceStep(bob.address, bouncedMsg);

    expect(minter.getJettonData().totalSupply).toEqual(100);
    expect(wallet.getWalletData().jettonBalance).toEqual(150);
    expect(wallet.getClaimedAmount()).toEqual(150);
}
