import "@acton/env"
import "@acton/io"
import "@acton/emulation/network"
import "@wrappers/MintlessSbtMinter.gen"
import "@wrappers/MintlessSbtWallet.gen"
import "utils/common"

fun main() {
    val wallet = deployerWallet();
    val minter = openMinter();
    val amount = env<coins>("BURN_AMOUNT_NANOS");
    if (amount == null) {
        println("Set BURN_AMOUNT_NANOS.");
        throw 1004;
    }

    val owner = env<address>("OWNER_ADDRESS") ?? wallet.address;
    val walletAddress = minter.getWalletAddress(owner);
    val jettonWallet = MintlessSbtWallet.fromAddress(walletAddress);
    val value = envCoins("BURN_VALUE_NANOS", ton("0.01"));
    jettonWallet
        .sendAskToBurn(
            wallet.address,
            0,
            amount!,
            wallet.address,
            null,
            { value },
        )
        .waitForFirstTransaction();

    println("Burn sent from jetton wallet {}", walletAddress);
}
