import "errors"

const MINTLESS_SBT_LEAF_TAG = 0x4d534254

fun makeClaimLeaf(
    minterAddress: address,
    version: uint64,
    ownerAddress: address,
    cumulativeAmount: coins,
): uint256 {
    return beginCell()
        .storeUint(MINTLESS_SBT_LEAF_TAG, 32)
        .storeAddress(minterAddress)
        .storeUint(version, 64)
        .storeAddress(ownerAddress)
        .storeCoins(cumulativeAmount)
        .endCell()
        .hash();
}

fun hashMerklePair(left: uint256, right: uint256): uint256 {
    return beginCell().storeUint(left, 256).storeUint(right, 256).endCell().hash();
}

fun verifyMerkleProof(leafHash: uint256, rootHash: uint256, proof: cell): bool {
    var currentHash = leafHash;
    var rest = proof.beginParse();

    while (rest.remainingBitsCount() > 0 || rest.remainingRefsCount() > 0) {
        assert (rest.remainingBitsCount() == 257) throw Errors.InvalidProof;
        assert (rest.remainingRefsCount() <= 1) throw Errors.InvalidProof;

        val siblingHash = rest.loadUint(256);
        val siblingOnRight = rest.loadUint(1) == 1;

        currentHash = siblingOnRight
            ? hashMerklePair(currentHash, siblingHash)
            : hashMerklePair(siblingHash, currentHash);

        if (rest.remainingRefsCount() == 0) {
            rest.assertEnd();
            return currentHash == rootHash;
        }
        rest = rest.loadRef().beginParse();
    }

    return currentHash == rootHash;
}
