# Try Charterbook yourself (sandbox fund)

The sandbox runs the same v15 code as the entry fund, at its own path. A script on our server plays its four working roles every 3 minutes (screening agent, compliance officer, administrator and reviewer), so you can go through the investor journey alone. In the entry fund, each of these keys is a separate role holder's.

- Sandbox factsheet: https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund
- Chain `onyx-1`, RPC `https://rpc.onyx.testnets.gno.land:443`
- Testnet GNOT for gas: https://faucet.gno.land (a few GNOT is plenty)
- gnokey: https://docs.gno.land/users/interact-with-gnokey

Prefer clicking? Each step on the factsheet's "Invest directly" list opens the call form for that function.

Set these once (replace `mykey` with the name of your gnokey key):

```
KEY=mykey
R=gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox
FUND=g15xuzdnzqqqch4eg0l4kz07kkwn5dfacnppcvs8
NET="-gas-fee 100000ugnot -gas-wanted 50000000 -chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443 -broadcast"
```

`FUND` is the sandbox fund realm's own address, which holds the escrow. You can check it with
`gnokey query vm/qeval -data "$R/fund.Address()" -remote https://rpc.onyx.testnets.gno.land:443`.

## 1. Get Test Dollar

```
gnokey maketx call -pkgpath $R/tusd -func Faucet $NET $KEY
```

100,000 tUSD arrive in your wallet.

## 2. Ask to be screened

```
gnokey maketx call -pkgpath $R/fund -func RequestEligibility $NET $KEY
```

Within about 3 minutes the [trail](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund:trail) shows the agent's screening and then "A wallet was found eligible, for 30 days, after the agent's screening". Check your status (eligible, expiry, restricted):

```
gnokey query vm/qeval -data "$R/fund.WalletStatus(\"<your address>\")" -remote https://rpc.onyx.testnets.gno.land:443
```

## 3. Subscribe one lot (10,000 tUSD)

```
gnokey maketx call -pkgpath $R/tusd -func Approve -args $FUND -args 10000000000 $NET $KEY
gnokey maketx call -pkgpath $R/fund -func Subscribe -args 10000000000 $NET $KEY
```

The [desk](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund:desk) shows your subscription in escrow. Within a few minutes the agent screens its source of funds and the officer accepts it.

## 4. Settlement

About 10 minutes after the desk first holds a request, it cuts the period off, the administrator proposes the NAV, the reviewer approves it, and the period is settled. Then open:

- your contract notes: `https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund:notes/<your address>`
- your monthly statement: `https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund:statement/<your address>/2026/12`

## 5. Redeem

```
gnokey maketx call -pkgpath $R/fund -func RequestRedemption -args 1 $NET $KEY
```

`-args 0` redeems everything. After the next settlement your notes show the redemption at that period's NAV, with the realised gain or loss, and the Test Dollar is back in your wallet.

## What the fund refuses (try it)

Each of these returns the error below and changes nothing. A refused call never reaches a block: the node runs it first and returns the error.

- `Subscribe` before you are eligible: "wallet is not eligible, or its eligibility has expired".
  `gnokey maketx call -pkgpath $R/fund -func Subscribe -args 10000000000 $NET $KEY`
- `DecideWallet` with your own key: "compliance officer only".
  `gnokey maketx call -pkgpath $R/fund -func DecideWallet -args <your address> -args true -args 30 -args x $NET $KEY`
- `ApproveOutflow` with your own key: "valuation reviewer only".
  `gnokey maketx call -pkgpath $R/fund -func ApproveOutflow -args 1 $NET $KEY`
