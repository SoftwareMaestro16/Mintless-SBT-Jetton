import "@stdlib/strings"
import "@acton/env"
import "@acton/fmt"
import "@acton/io"
import "@acton/emulation/scripts"
import "@contracts/storage"
import "@wrappers/MintlessSbtMinter.gen"

fun envString(name: string, fallback: string): string {
    return env<string>(name) ?? fallback;
}

fun envCoins(name: string, fallback: coins): coins {
    return env<coins>(name) ?? fallback;
}

fun emptyCell(): cell {
    return beginCell().endCell();
}

fun setOptionalImage(mutate metadata: OnchainMetadataReply) {
    val value = env<string>("JETTON_IMAGE");
    if (value != null && !value!.equalTo("")) {
        metadata.contentDict.set("image".sha256(), value!.prefixWith00());
    }
}

fun setOptionalMerkleDumpUri(mutate metadata: OnchainMetadataReply) {
    val value = env<string>("MINTLESS_MERKLE_DUMP_URI");
    if (value != null && !value!.equalTo("")) {
        metadata.contentDict.set("mintless_merkle_dump_uri".sha256(), value!.prefixWith00());
    }
}

fun setOptionalPayloadApiUri(mutate metadata: OnchainMetadataReply) {
    val value = env<string>("CUSTOM_PAYLOAD_API_URI");
    if (value != null && !value!.equalTo("")) {
        metadata.contentDict.set("custom_payload_api_uri".sha256(), value!.prefixWith00());
    }
}

fun setOptionalUri(mutate metadata: OnchainMetadataReply, envName: string) {
    val value = env<string>(envName);
    if (value != null && !value!.equalTo("")) {
        metadata.contentDict.set("uri".sha256(), value!.prefixWith00());
    }
}

fun scriptDecimals(): string {
    val raw = envString("JETTON_DECIMALS", "9");
    val value = parseInt(raw);
    if (value < 0 || value > 255) {
        println("JETTON_DECIMALS must be an integer from 0 to 255.");
        throw 1002;
    }
    return raw;
}

fun scriptMetadata(): cell {
    var metadata: OnchainMetadataReply = { contentDict: [] };
    metadata
        .contentDict
        .set(
            "name".sha256(),
            envString("JETTON_NAME", "Mintless SBT Jetton").prefixWith00(),
        );
    metadata.contentDict.set("symbol".sha256(), envString("JETTON_SYMBOL", "MSBT").prefixWith00());
    metadata.contentDict.set("decimals".sha256(), scriptDecimals().prefixWith00());
    metadata
        .contentDict
        .set(
            "description".sha256(),
            envString(
                "JETTON_DESCRIPTION",
                "Mintless non-transferable SBT Jetton with cumulative Merkle claims.",
            ).prefixWith00(),
        );
    setOptionalImage(mutate metadata);
    setOptionalUri(mutate metadata, "JETTON_URI");
    setOptionalMerkleDumpUri(mutate metadata);
    setOptionalPayloadApiUri(mutate metadata);
    return metadata.toCell();
}

fun targetMinterForDeploy(deployer: address): MintlessSbtMinter {
    return MintlessSbtMinter.fromStorage({
        totalSupply: 0,
        adminAddress: env<address>("JETTON_ADMIN") ?? deployer,
        metadata: scriptMetadata(),
        merkleRoot: 0,
        merkleVersion: 0,
        merkleContent: emptyCell(),
    });
}

fun requireMinterAddress(): address {
    val minter = env<address>("MINTER_ADDRESS");
    if (minter == null) {
        println("Set MINTER_ADDRESS or pass it through your environment.");
        throw 1001;
    }
    return minter!;
}

fun openMinter(): MintlessSbtMinter {
    return MintlessSbtMinter.fromAddress(requireMinterAddress());
}

fun deployerWallet(): ActonWallet {
    return scripts.wallet(envString("ACTON_WALLET", "deployer"));
}
