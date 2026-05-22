import "@acton/io"
import "@acton/emulation/network"
import "@acton/emulation/scripts"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val deployer = deployerWallet();
    val minter = targetMinterForDeploy(deployer.address);
    val deployValue = envCoins("DEPLOY_VALUE_NANOS", ton("0.03"));

    println("Deploying MintlessSbtMinter from {}", deployer.address);
    println("Deploy value: {}", deployValue);
    if (!scripts.isContractDeployed(minter.address)) {
        minter.deploy(deployer.address, { value: deployValue }).waitForFirstTransaction();
    }

    println("MINTER_ADDRESS={}", minter.address);
    println("Admin: {}", minter.getMintlessData().adminAddress);
    println("Total supply: {}", minter.getJettonData().totalSupply);
}
