import "@acton/env"
import "@acton/io"
import "@acton/emulation/network"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val deployer = deployerWallet();
    val minter = openMinter();
    val newAdmin = env<address>("NEW_ADMIN_ADDRESS");
    minter
        .sendChangeMinterAdmin(deployer.address, 0, newAdmin, { value: ton("0.02") })
        .waitForFirstTransaction();
    println("Admin update sent. New admin: {}", newAdmin);
}
