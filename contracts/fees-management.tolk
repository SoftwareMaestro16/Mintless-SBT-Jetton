import "errors"

const MIN_CLAIM_VALUE = ton("0.01")
const MIN_BURN_VALUE = ton("0.01")

fun checkAmountIsEnoughToClaim(msgValue: coins) {
    assert (msgValue >= MIN_CLAIM_VALUE) throw Errors.NotEnoughGas;
}

fun checkAmountIsEnoughToBurn(msgValue: coins) {
    assert (msgValue >= MIN_BURN_VALUE) throw Errors.NotEnoughGas;
}
