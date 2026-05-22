import "@acton/io"
import "@acton/emulation/network"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val deployer = deployerWallet();
    val minter = openMinter();
    minter
        .sendChangeMinterMetadata(deployer.address, 0, scriptMetadata(), { value: ton("0.02") })
        .waitForFirstTransaction();
    println("Metadata update sent for {}", minter.address);
}
