<p align="center"><img src="docs/brand/charterbook_logo_v4.png" alt="Charterbook logo" width="180"></p>

# Charterbook

**An investment fund whose rules are code.** Who can move the money, who may invest and how you are paid when you leave are written in Gno and enforced by the fund itself, live on gno.land mainnet. The manager can never move money alone. A screening agent checks each wallet that asks to invest, but it can only recommend: a human compliance officer decides. Every investor gets contract notes and monthly and annual statements, drawn by the same code.

▶ **Demo video (2½ min):** [youtu.be/4RILlMAJi90](https://youtu.be/4RILlMAJi90)
📄 **Article:** [When the prospectus runs: building a fund whose rules are code on gno.land](https://medium.com/@brilliantnodes/when-the-prospectus-runs-building-a-fund-whose-rules-are-code-on-gno-land-825f822a0aff)
🧪 **Try it yourself:** [the sandbox fund](#try-it-yourself), about 5 minutes of commands, and your own contract note about 10 minutes later
🌐 **The entry fund on gno.land mainnet:** [factsheet](https://gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook/fund) · [trail](https://gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook/fund:trail) · [source](https://gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook/fund$source)
🔎 **The same code on the Onyx testnet, with a longer history:** [factsheet](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund) · [trail](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:trail) · [source](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund$source)

[![The entry fund's factsheet on the Onyx testnet, drawn by the fund's own code](docs/factsheet_v15.jpg)](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund)

> Demonstration deployment on gno.land mainnet (chain `gnoland-1`), with a testnet copy and sandbox on Onyx. Fictional fund and parties, test tokens without value. Not operated by any regulated firm. Unaudited code. Not an offer.

## See it in 60 seconds

No wallet and no install needed.

1. **Open the [mainnet fund](https://gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook/fund).** The fund draws its own factsheet: NAV per share, holdings, roles, and how many compliance decisions followed an agent screening.
2. **Open its [trail](https://gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook/fund:trail).** Every decision with its block height and role: the agent's screening, then the officer's decision; the manager's payment proposal, then the reviewer's approval.
3. **Watch the [2½-minute video](https://youtu.be/4RILlMAJi90)**, or read the [article](https://medium.com/@brilliantnodes/when-the-prospectus-runs-building-a-fund-whose-rules-are-code-on-gno-land-825f822a0aff).
4. **Want to press the buttons?** Use the [sandbox fund](#try-it-yourself) (testnet, free GNOT). The first call takes a minute; a script plays the officer, administrator and reviewer, so your subscription settles in about 10 minutes.

## Why gno.land

Most tokenised funds put only the token on chain. The rules (who may invest, how the NAV is set, who approves a payment) stay in documents and back-office systems. Of the 12 largest tokenised Treasury funds, two treat the chain as the official record (The Block, 15 Oct 2026).

On gno.land the code itself is stored on the chain as readable source, in a Go-like language any developer can read, and a realm's own `Render()` draws its pages. So Charterbook's terms, its register, its trail and every investor's statements are produced by the code anyone can open with the **source** button, not by a website the manager runs. Session keys that the chain limits to one realm let the screening agent work without ever being able to decide.

## Try it yourself

The **[sandbox fund](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15_sandbox/fund)** runs the same v15 code at its own path. A script on our server plays its four working roles every 3 minutes (screening agent, compliance officer, administrator and reviewer), so you can go through the whole investor journey alone. The sandbox factsheet says so at the top.

You need a key with a few testnet GNOT on Onyx, for gas (from the [faucet](https://faucet.gno.land)). Use [gnokey](https://docs.gno.land/users/interact-with-gnokey) with `-chainid onyx-1 -remote https://rpc.onyx.testnets.gno.land:443`, or the call forms that the factsheet's "Invest directly" links open.

| Step | What to call | What you see |
|---|---|---|
| 1 | `tusd.Faucet()` | 100,000 Test Dollar in your wallet |
| 2 | `fund.RequestEligibility()` | "A wallet asked to be screened" on the trail |
| 3 | wait about 3 minutes | the agent's screening, then "A wallet was found eligible, for 30 days, after the agent's screening" |
| 4 | `tusd.Approve(g15xuzdnzqqqch4eg0l4kz07kkwn5dfacnppcvs8, 10000000000)`, then `fund.Subscribe(10000000000)` | your subscription in escrow on the desk; the agent screens its source of funds and the officer accepts it |
| 5 | wait about 10 minutes | the period is cut off, valued with two keys and settled |
| 6 | open `fund:notes/<your address>` and `fund:statement/<your address>/2026/12` | your own contract note and monthly statement |
| 7 | `fund.RequestRedemption(1)`, wait, open your notes again | your redemption at the next NAV, with the realised gain or loss |

Copy-paste commands for each step: [`docs/try_it_v2.md`](docs/try_it_v2.md). Amounts are in micro-units: one lot of 10,000 tUSD is `10000000000`. We ran this path ourselves with a new wallet: from the first call to a settled subscription took about 9 minutes ([`evidence/sandbox_judge_test_v15_v1.txt`](evidence/sandbox_judge_test_v15_v1.txt)).

## A 2-minute tour of the entry fund

Open these in order. Every page is drawn by the fund's own code.

1. **[Factsheet](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund).** The fund now: NAV per share, holdings, roles, and how many compliance decisions followed an agent screening.
2. **[Trail](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:trail).** Every decision with its block height and role: the agent's screening, then the officer's decision; the manager's payment proposal, then the reviewer's countersignature; a role holder's key replaced after notice.
3. **[Contract notes of an investor](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:notes/g1pw2ruhkd7vemkgljpee3scl5lgh2r2xme9wsrd)** and their **[monthly statement](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:statement/g1pw2ruhkd7vemkgljpee3scl5lgh2r2xme9wsrd/2026/12)**.
4. **[The nominee](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund/nominee)**: a pseudonymous sub-account holds shares, with no investor wallet in the register.
5. **[Terms](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:terms)** and the **[memorandum](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:memorandum)**: every figure formatted from the constants the code enforces; the memorandum's SHA-256 is on chain.
6. Press **source** on any page to read the code that drew it.

## What happened on chain

Two dealing periods were run end to end on 7 Dec 2026, each role signing with its own key, and a role holder's key was replaced after its notice period. The heights below are in the fund's [trail](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:trail); the transaction hashes are in [`evidence/demo_v15_onyx_v1.txt`](evidence/demo_v15_onyx_v1.txt).

| Height | Who | What |
|---:|---|---|
| 1,697,126 | deployer | Fund launched. Memorandum v14.0 (unchanged in v15), SHA-256 `2d7e7d4e…3ddc`. Period 1 open. |
| 1,697,130–1,697,134 | investors | Three wallets ask to be screened. |
| 1,697,142 | compliance officer | Registers the screening agent's session key, limited by the chain to this fund. |
| 1,697,144–1,697,149 | screening agent | Records the fingerprints of the six official sanctions lists it screens against. |
| 1,697,150–1,697,364 | screening agent | Posts its screening of the three wallets and of the nominee's batch: recommendations only. |
| 1,697,365–1,697,374 | compliance officer | Five decisions on four wallets: two found eligible after the agent's screening, one found not eligible and then restricted, and the nominee's own wallet found eligible without a screening, with the reason on the trail. |
| 1,697,385–1,697,386 | investors | Two direct subscriptions placed in escrow. |
| 1,697,389–1,697,395 | screening agent, compliance officer | The agent screens each subscription's source of funds; the officer accepts both. |
| 1,697,396–1,697,402 | nominee, compliance officer | A deposit, a pseudonymous sub-account, the officer's batch attestation, and a third subscription. |
| 1,697,404–1,697,412 | administrator, reviewer | Period 1 cut-off; the NAV proposed by one and approved by the other; 400 shares issued for 40,000 tUSD. |
| 1,697,414 | manager | Proposes an investment of 15,000 tUSD in NOTE-X. |
| 1,697,416 | reviewer | Countersigns, and only then is it paid. |
| 1,697,417 | investor | Asks to redeem one lot. |
| 1,697,419–1,697,425 | administrator, reviewer | Period 2: NAV per share 101.499992, approved; the redemption paid (10,119.999422 tUSD, performance fee 29.9998); 100 shares cancelled. |
| 1,697,427 | manager | Proposes to replace the auditor's key. |
| 1,697,430 | reviewer | Approves. The change shows on the factsheet with the date it takes effect, one day later. |
| 1,764,668 | any wallet | Puts the change into effect once the notice has passed (10 Dec 2026). Anyone may make this call; the code checks the approval and the date. |

The demo also tried nine calls that the fund must refuse, and it refused each one: launching before the nominee had confirmed itself; a role holder as the nominee's operator; the agent's session key where a master key is needed; the officer deciding on a wallet the agent had not screened; a subscription from a wallet found not eligible; the manager approving his own investment; a role holder approving its own proposal; the auditor approving a role change; and completing a role change before its notice had passed. A refused call never reaches a block (the node runs it first and returns the error), so these refusals are in the transcript with the error each one returned, not on the trail.

### The sanctions-list fingerprints

The agent publishes the SHA-256 of each official file it used, never any investor data. Anyone can download the file of that date and compare. They are on the fund's [lists page](https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund:lists), posted at heights 1,697,144–1,697,149.

| List | Published | SHA-256 |
|---|---|---|
| UN Security Council Consolidated List | 2026-12-06 | `2e80c0ec9132f856c330e4f7d278c34f31466e9a8e851eb4e4a7249fc9df6eed` |
| UAE Local Terrorist List | 2026-05-12 | `83d46617a1f9cc8045fbec031a98aac568f5fd7e6f8d9670a5b53606dd87f858` |
| OFAC Specially Designated Nationals List | 2026-12-07 | `77d9395b6853881820a9ed45e804f829025de2823523670833a087ae66fbd172` |
| OFAC Consolidated (non-SDN) List | 2026-11-04 | `62c201c17f36f98e0006d79177795fde07ac98dc936b1fe4ba4942689e16d0d9` |
| EU Financial Sanctions Files (consolidated) | 2026-12-07 | `a505edfa6c5b516bcfee4ce7047ac44744085e74300e80cd93155eafd7e343ba` |
| UK Sanctions List | 2026-12-07 | `0c3100f3cba8b86f56d87217a606606681b1b2ae78f2260d8d9e0bfa357f71ab` |

## Design

- **Two keys for every outflow.** The manager proposes and the independent valuation reviewer countersigns. The manager cannot move money alone.
- **Two keys for every NAV.** The administrator proposes and the reviewer approves.
- **The agent recommends, a human decides.** An investor asks on chain to be screened. The agent's session key, limited by the chain to the fund, posts its screening; the officer can decide on a wallet only after that, or with a recorded reason that the trail shows and the factsheet counts apart. The fund refuses any decision signed by the agent.
- **A lost key does not stall the fund.** Two of the manager, administrator, reviewer and compliance officer, neither of them the holder being replaced, can replace any role's key. It takes effect after a notice period shown on the factsheet, so investors can redeem first.
- **No exit waits for good.** Redemptions are gated at 10% of NAV a period, carried requests first, and a whole-holding rest that lots cannot pay is paid from cash above the gate.
- **Settlement in batches**, so the fund keeps working at the gas cap however many investors it has.
- **A nominee for privacy.** Investors can hold through pseudonymous sub-accounts; no investor wallet appears in the register.
- **Contract notes, monthly and annual statements** for every holder and sub-account, from the same notes.
- **A trail of everything**, with height and role.

## Limits and trust assumptions

Stated plainly, because a fund's investors would ask:

- **In this demo, every role key is ours.** The manager, administrator, independent valuation reviewer, compliance officer and auditor keys, and the screening agent's session key, are all held by our team, kept apart on our server. In a real fund each would be held by a different person or firm; the code is what keeps them apart, and the refusals above show it does.
- **The NAV is a human input.** The administrator enters the instrument marks and the reviewer approves them. The code checks the two keys and the move tolerance, not the price itself.
- **Two role holders acting together** could replace a third. The notice period is the investors' protection, as with a change of directors.
- **The screening agent matches rules, not judgement.** It compares names, dates of birth, nationalities and listed digital-currency addresses against the six official lists (Levenshtein distance and transliteration rules). It writes a memo; an AI-written summary is optional and was not used in the live run. In the sandbox there is no identity data, so the agent can only check the wallet address.
- **Wallets are pseudonymous, not anonymous.** Direct compliance decisions are public transactions that name the wallet. The nominee keeps investor wallets out of the register.
- **Dealing is monthly in the terms; the demo periods lasted minutes.** The fees on the pages are therefore tiny.
- **One fund per deployment.** The terms are constants in `src_v15/fund/terms.gno`; a second fund means a new deployment. Only `fundmath` is a reusable package.
- **The testnet can be reset.** If the links stop answering, the replay tests and the evidence files reproduce every figure.

## Code

```
src_v15/fundmath/   fixed-point arithmetic (a reusable p/ package)
src_v15/tusd/       Test Dollar, the dealing currency
src_v15/fund/       the fund realm
src_v15/nominee/    the nominee realm
agent_v5/           the screening agent (Python 3, standard library only)
onyx/               deploy, demo and sandbox scripts for Onyx
evidence/           transcripts with transaction hashes, chain checks and test runs
history/            the earlier versions (v11 to v14), also live on Onyx
```

Toolchain: gno v1.8.0-rc.1. Every `.gno` file on chain at `g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15` is identical to the same file in `src_v15/`, once the local import paths (`cbtest/charterbook`) are mapped to the deployed ones. Bundle SHA-256 `f22dc908898aad1a72b4e5f525211f55037a73ea23e336afd84d4547de5c67fc`. All 20 files were read back over RPC for the entry fund and the sandbox ([`evidence/chain_check_v15_charterbook15_v1.txt`](evidence/chain_check_v15_charterbook15_v1.txt), [`evidence/chain_check_v15_charterbook15_sandbox_v1.txt`](evidence/chain_check_v15_charterbook15_sandbox_v1.txt)); `tools/chain_check_v3.py` repeats the check.

### Tests

199 tests for the on-chain code, all passing ([`evidence/test_run_v15_v1.txt`](evidence/test_run_v15_v1.txt)):

| Package | Tests | What they cover |
|---|---:|---|
| `fundmath` | 36 | 128-bit money arithmetic, rounding in the remaining investors' favour, fees, share issue and cancellation, the redemption gate and its last-exit rule, the performance fee and high-water mark |
| `tusd` | 8 | the faucet and its cooldown, transfers, the issuer desk, burning, pages |
| `fund` | 145 | set-up and launch checks; requests to be screened; compliance (a decision needs the agent's screening, and the agent can never decide); dealing; two-key NAV; payments, receipts and expenses; suspension; compulsory redemption; the gate and carried requests; crystallisation; wind-down and closure; restricted holders; replacing a role holder's key after notice; the nominee route; pages, contract notes, and monthly and annual statements |
| `nominee` | 10 | permissions, the officer's attestation, deposits, two-key payments, the page |

Five tests re-run the live demos of v11 to v15 step by step in the test VM and check that every key figure matches what the chain shows, to the micro-unit. For the v15 run above: NAV 40,599.996891, NAV per share 101.499992, redemption 10,119.999422 tUSD, performance fee 29.9998, and 30,449.997669 tUSD after settlement.

Our tests found one weak point, in v11: two investors leaving the fund could wait forever at the redemption gate. We fixed it in v12, tested the fix, and redeployed ([the finding](notes/finding_gate_near_minimum_exits_v2.md)).

```
go install github.com/gnolang/gno/gnovm/cmd/gno@v1.8.0-rc.1
tools/gno_test_v5.sh
```

The agent's session key cannot be made in a unit test, so the unit tests check that every other signer is refused; the agent's own calls ran on chain (its screenings and list fingerprints are on the trail).

### The screening agent

```
cd agent_v5
python3 -m charterbook_agent download --out lists
python3 -m charterbook_agent screen --lists lists/<stamp> --subjects demo/subjects_demo.json --out runs/demo
python3 -m unittest discover -s tests -v
```

107 tests. Four of them run only against downloaded real lists (`CB_REAL_LISTS=lists/<stamp>`).

## Glossary

| Term | Meaning |
|---|---|
| NAV | Net asset value: what the fund owns less what it owes. Divided by the shares, it is the price of one share. |
| Dealing period | The window in which orders are taken; all orders of a period are dealt at that period's one NAV. |
| Lot | The dealing unit: 10,000 tUSD. |
| Gate | A cap on redemptions per period (10% of NAV), so one large exit cannot force a fire sale. |
| High-water mark | The highest price an investor has paid the performance fee at; the fee is charged only on gains above it. |
| Nominee | An account that holds shares for many investors, so their wallets stay out of the register. |
| Contract note | The record of one issue or cancellation of shares, with price, cost and gain or loss. |
| Session key | A key the chain limits to one realm and an expiry date; the agent uses one and can never decide. |

## Versions

| Version | Date | What changed |
|---|---|---|
| v11 | 29 Nov 2026 | First full deployment and two-period demo. |
| v12 | 4 Dec 2026 | Our tests found that two small exits could wait for good at the redemption gate; fixed and redeployed. |
| v13 | 4 Dec 2026 | Monthly statements next to the annual ones. |
| v14 | 7 Dec 2026 | Requests to be screened, the agent's screening required and on the trail, replacing a lost role key after notice, and the sandbox fund. |
| v15 | 7 Dec 2026 | The sandbox's note shown first on its factsheet, and wording fixes on the pages. The entry fund. |

## Licence

Copyright (c) 2026 Brilliant Nodes. The code deployed on gno.land (`src_v15/` and `history/`) is under the GNO GPL, as the gno.land Contributor License Agreement requires. Everything else (the screening agent, the scripts, the documentation and the video) is all rights reserved; judges and organisers may view and run it to evaluate the entry. See `LICENSE`.

Built by Brilliant Nodes, on gno.land.
