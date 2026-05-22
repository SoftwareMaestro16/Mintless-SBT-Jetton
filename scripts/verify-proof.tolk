import "@acton/env"
import "@acton/io"
import "@contracts/merkle"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val minter = openMinter();
    val owner = env<address>("OWNER_ADDRESS");
    val amount = env<coins>("CUMULATIVE_AMOUNT_NANOS");
    val proof = env<cell>("PROOF_CELL_BOC");

    if (owner == null) {
        println("Set OWNER_ADDRESS.");
        throw 1003;
    }
    if (amount == null) {
        println("Set CUMULATIVE_AMOUNT_NANOS in raw elementary units.");
        throw 1004;
    }
    if (proof == null) {
        println("Set PROOF_CELL_BOC.");
        throw 1005;
    }

    val data = minter.getMintlessData();
    if (data.merkleVersion == 0) {
        println("No active Merkle root on {}", minter.address);
        throw 1006;
    }

    val leaf = makeClaimLeaf(minter.address, data.merkleVersion, owner!, amount!);
    val ok = verifyMerkleProof(leaf, data.merkleRoot, proof!);

    println("MINTER_ADDRESS={}", minter.address);
    println("OWNER_ADDRESS={}", owner!);
    println("CUMULATIVE_AMOUNT_NANOS={}", amount!);
    println("MERKLE_VERSION={}", data.merkleVersion);
    println("MERKLE_ROOT=0x{:x}", data.merkleRoot);
    println("PROOF_VALID={}", ok);

    if (!ok) {
        throw 1007;
    }
}
