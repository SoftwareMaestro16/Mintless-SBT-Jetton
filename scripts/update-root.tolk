import "@acton/env"
import "@acton/io"
import "@acton/emulation/network"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val deployer = deployerWallet();
    val minter = openMinter();
    val root = env<uint256>("MERKLE_ROOT");
    val version = env<uint64>("MERKLE_VERSION");
    if (root == null || version == null) {
        println("Set MERKLE_ROOT and MERKLE_VERSION.");
        throw 1002;
    }

    val value = envCoins("ROOT_UPDATE_VALUE_NANOS", ton("0.02"));
    val content = env<cell>("MERKLE_CONTENT") ?? emptyCell();
    minter
        .sendUpdateMerkleRoot(
            deployer.address,
            0,
            root!,
            version!,
            content,
            { value },
        )
        .waitForFirstTransaction();

    println("Updated root to 0x{:x}, version {}", root!, version!);
}
