import "@acton/io"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val minter = openMinter();
    val jetton = minter.getJettonData();
    val mintless = minter.getMintlessData();

    println("MINTER_ADDRESS={}", minter.address);
    println("total_supply={}", jetton.totalSupply);
    println("mintable={}", jetton.mintable);
    println("admin={}", jetton.adminAddress);
    println("merkle_root=0x{:x}", mintless.merkleRoot);
    println("merkle_version={}", mintless.merkleVersion);
}
