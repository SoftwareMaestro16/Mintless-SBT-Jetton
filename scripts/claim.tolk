import "@acton/env"
import "@acton/io"
import "@acton/emulation/network"
import "@wrappers/MintlessSbtMinter.gen"
import "utils/common"

fun main() {
    val wallet = deployerWallet();
    val minter = openMinter();
    val owner = env<address>("OWNER_ADDRESS") ?? wallet.address;
    val cumulativeAmount = env<coins>("CUMULATIVE_AMOUNT_NANOS");
    val proof = env<cell>("PROOF_CELL_BOC");
    if (cumulativeAmount == null || proof == null) {
        println("Set CUMULATIVE_AMOUNT_NANOS and PROOF_CELL_BOC.");
        throw 1003;
    }

    val value = envCoins("CLAIM_VALUE_NANOS", ton("0.01"));
    minter
        .sendClaimMintless(
            wallet.address,
            0,
            owner,
            cumulativeAmount!,
            proof!,
            { value },
        )
        .waitForFirstTransaction();

    println("Claim sent for owner {}", owner);
}
