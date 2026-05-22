import "@stdlib/strings"
import "@acton/emulation/network"
import "@acton/emulation/testing"
import "@acton/testing/expect"
import "@contracts/merkle"
import "@contracts/messages"
import "@contracts/storage"
import "@wrappers/MintlessSbtMinter.gen"
import "@wrappers/MintlessSbtWallet.gen"

const CLAIM_MSG_VALUE = ton("0.01")
const LOW_CLAIM_MSG_VALUE = ton("0.009")
const BURN_MSG_VALUE = ton("0.01")
const LOW_BURN_MSG_VALUE = ton("0.009")
const DEPLOY_MSG_VALUE = ton("0.03")

fun buildTestMetadata(name: string = "Mintless SBT Jetton", symbol: string = "MSBT"): cell {
    var metadata: OnchainMetadataReply = { contentDict: [] };
    metadata.contentDict.set("name".sha256(), name.prefixWith00());
    metadata.contentDict.set("symbol".sha256(), symbol.prefixWith00());
    metadata.contentDict.set("decimals".sha256(), "0".prefixWith00());
    metadata
        .contentDict
        .set("description".sha256(), "Mintless non-transferable SBT Jetton".prefixWith00());
    return metadata.toCell();
}

fun emptyProof(): cell {
    return beginCell().endCell();
}

fun proofNode(siblingHash: uint256, siblingOnRight: bool, next: cell? = null): cell {
    var b = beginCell().storeUint(siblingHash, 256).storeUint(siblingOnRight ? 1 : 0, 1);
    if (next != null) {
        b.storeRef(next!);
    }
    return b.endCell();
}

fun emptyContentCell(): cell {
    return beginCell().endCell();
}

fun deployMinter(): (MintlessSbtMinter, Treasury, Treasury, Treasury) {
    val admin = testing.treasury("admin");
    val alice = testing.treasury("alice");
    val bob = testing.treasury("bob");

    val minter = MintlessSbtMinter.fromStorage({
        totalSupply: 0,
        adminAddress: admin.address,
        metadata: buildTestMetadata(),
        merkleRoot: 0,
        merkleVersion: 0,
        merkleContent: emptyContentCell(),
    });

    val deployResult = minter.deploy(admin.address, { value: DEPLOY_MSG_VALUE });
    expect(deployResult).toHaveSuccessfulDeploy({ to: minter.address });

    return (minter, admin, alice, bob);
}

fun walletOf(minter: MintlessSbtMinter, owner: address): MintlessSbtWallet {
    return MintlessSbtWallet.fromAddress(minter.getWalletAddress(owner));
}

fun walletWithState(
    minter: MintlessSbtMinter,
    owner: address,
    balance: coins,
    claimedCumulative: coins,
): MintlessSbtWallet {
    return MintlessSbtWallet.fromStorage({
        jettonBalance: balance,
        claimedCumulative,
        ownerAddress: owner,
        minterAddress: minter.address,
    });
}

fun updateSingleLeafRoot(
    minter: MintlessSbtMinter,
    admin: Treasury,
    version: uint64,
    owner: address,
    cumulativeAmount: coins,
): uint256 {
    val root = makeClaimLeaf(minter.address, version, owner, cumulativeAmount);
    val res = minter.sendUpdateMerkleRoot(
        admin.address,
        version,
        root,
        version,
        emptyContentCell(),
        { value: ton("0.2") },
    );
    expect(res).toHaveSuccessfulTx<UpdateMerkleRoot>({
        from: admin.address,
        to: minter.address,
    });
    return root;
}

fun claim(
    minter: MintlessSbtMinter,
    sender: Treasury,
    owner: address,
    cumulativeAmount: coins,
    proof: cell,
): SendResultList {
    return minter.sendClaimMintless(
        sender.address,
        0,
        owner,
        cumulativeAmount,
        proof,
        { value: CLAIM_MSG_VALUE },
    );
}

fun inlineEmptyPayload(): PayloadInline {
    return PayloadInline { value: beginCell().endCell().beginParse() };
}
