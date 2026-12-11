*Brilliant Nodes · About 9 minutes*

## Abstract

Tokenised funds have grown quickly, from about USD 16 billion of tokenised real-world assets in mid-2025 to about USD 37 billion in mid-2026 [3]. Yet in most of them only the token lives on a blockchain. The rules that decide who may invest, who can move the money and how an investor leaves still live in a PDF and in an administrator's database. This article describes Charterbook, a test fund whose dealing rules are written as code and run on the gno.land testnet. We argue that gno.land suits this kind of system unusually well, for one main reason: the contract's readable source and its human-readable pages are themselves on chain. We describe what the code enforces, how we tested it against the live chain, what it does not solve, and where further research is needed.

## 1. The problem: the token is on chain, the rules are not

Nick Szabo's 1997 idea of the smart contract was to embed the terms of an agreement in the systems that carry it out, so that breaking them becomes expensive or impossible [1]. Two years later Lawrence Lessig put it more briefly: in digital systems, code acts as law [2]. A quarter of a century on, tokenised funds mostly do not work that way. A token standard such as ERC-3643 can stop a transfer to a wallet that has not passed identity checks [7]. That is useful, but it covers transfers, not the fund. The net asset value (NAV), subscriptions and redemptions, fees, gates and the replacement of a manager are still handled off chain.

Regulators have noticed the gap. In April 2026 the ECB put the tokenised money market fund market at about EUR 7 billion, roughly double the year before. It named, among other risks, a mismatch between instant token redemption and fixed fund dealing cut-offs, run risk, and weaknesses in smart contracts and oracles [4]. In November 2026 IOSCO's monitoring report listed legal certainty, custody, operational resilience and fragmentation as open questions [3]. In short, investors are asked to trust that the token and the paperwork match.

## 2. Why gno.land

We could have built Charterbook on any smart-contract chain. We chose gno.land because four of its design choices line up with what a fund needs: rules that anyone can read, records that cannot drift from those rules, and code that reviewers outside engineering can follow.

**The source code is the thing on chain.** On most smart-contract platforms the chain stores compiled bytecode. Readable source is published separately, and a block explorer checks that it compiles to the same bytes. On gno.land a contract (a "realm") is uploaded as Gno source and run by the GnoVM interpreter, so the code you read is the code that runs. Every page has a Source tab [5]. For a fund, that means the dealing rules are published, versioned and executed in one place. The prospectus and the program are the same document.

**The contract draws its own pages.** A realm can expose a Render() function, and gno.land's web front end, gnoweb, turns its output into pages. Charterbook's factsheet, terms, investor register, audit trail, contract notes and statements are all produced this way, from the fund's state, at the moment you look. No separate website, indexer or database exists that could fall out of step with the chain. In conventional fund administration, reconciling those copies is a job in itself.

IMG factsheet_top.jpg|Figure 1. Charterbook's factsheet on the gno.land testnet, drawn by the fund's own code: dealing period, approved NAV, shares in issue and a pending role change.

**It is Go.** Gno is an interpreted version of Go, one of the most widely read languages in back-end engineering. Our gate, fee and settlement rules are short, plain functions that a fund lawyer, an auditor or a compliance officer can follow with some help. Gno also persists the state of ordinary Go variables automatically after each transaction [5]. We wrote no storage layouts or serialisation code, which removes a whole class of mistakes from a codebase where every figure must reconcile.

IMG source.jpg|Figure 2. The same page's Source tab: the two-key outflow rule as it runs on chain. Only the valuation reviewer can countersign, and only against the NAV of the period in which the payment was proposed.

**Small packages, imported by path.** Our exact-decimal arithmetic lives in a separate pure package, fundmath. The fund realm imports it by its on-chain path, and anyone else can reuse it. Shared, immutable building blocks matter in finance, where every firm re-implementing rounding rules is a known source of error.

A fifth point concerns the chain rather than the language. gno.land plans to choose its validators through Proof of Contribution, in which a contributors' DAO rather than the largest token holders selects validators [6]. The design is still evolving, and we make no claims about its final form. For regulated finance, however, a chain whose governance cannot simply be bought is worth studying.

## 3. What the code enforces

Charterbook implements six rules, each of which we exercised on the live testnet:

- **Two keys for every payment.** The manager proposes an outflow, and an independent valuation reviewer countersigns it. In our live demo the manager tried to approve the manager's own 15,000 tUSD investment, and the fund refused.
- **Two keys for every NAV.** The administrator proposes a NAV per share and the reviewer approves it. Nothing settles until both have signed.
- **The agent recommends, a human decides.** A screening agent checks a wallet against six official sanctions lists, recording a SHA-256 fingerprint of each list, and posts its recommendation with a session key that the chain limits to this fund. When that key tried to make the decision itself, the fund refused. A compliance officer decides.
- **A lost key does not stall the fund.** Two other role holders can replace a role, after a notice period that every investor can see. Role change #1 completed on 10 Dec 2026.
- **No exit waits for ever.** A 10% redemption gate carries unpaid requests forward in order. In an earlier version our own tests found two exits that could wait at the gate indefinitely. We fixed this and redeployed. This is the liquidity-mismatch risk the ECB describes [4], handled in code rather than in a side letter.
- **Privacy through a nominee.** Investors hold through a nominee, so no investor wallet appears in the public register.

IMG trail_outflow.jpg|Figure 3. The audit trail: the manager proposes an outflow and the reviewer countersigns it before anything is paid. Every row gives its block height.

IMG lists.jpg|Figure 4. The six official sanctions lists the agent screens against. Each snapshot is recorded by date and SHA-256 fingerprint, so a screening can later be checked against exactly the list that was used.

## 4. How we tested it

The on-chain code has 199 tests, all passing. Five of them replay the live demonstration step by step and check every key figure to the micro-unit. We checked every file deployed on chain against the repository over RPC. The repository keeps transcripts with the transaction hash of every step, along with the nine refusals and their exact error messages. Because the pages are drawn by the contract, a reader can check every claim in this article by opening the fund.

IMG note.jpg|Figure 5. A contract note issued by the fund's code at a stated block height, with the rounding rules explained on the page.

IMG trail_role.jpg|Figure 6. Role change #1 on the trail: proposed, approved by a second role holder, and effective only after a notice period that every investor can see.

## 5. Limits, stated plainly

Charterbook is a test deployment: a fictional fund, test tokens without value and unaudited code. It is not an offer. In the demonstration every role key is ours. In a real fund each would belong to a different person or firm. The NAV is a human input that the code checks for two signatures, not for price. On-chain rules do not replace a legal wrapper, a regulator or a custodian. They narrow the gap between what a fund promises and what it does.

## 6. Further research

- **Verified rules.** Property-based testing and formal methods could prove invariants such as "units issued always equal units held" or "no request waits beyond N periods" over every possible order of calls, not only the ones we tested [9].
- **The NAV oracle.** Two signatures catch collusion poorly. Research is needed on multi-party NAV attestation, independent pricing feeds and how disputes over a published NAV are resolved on chain.
- **Privacy with proof.** A nominee hides wallets, but zero-knowledge proofs could let an investor show eligibility or sanctions clearance without revealing identity, even to the nominee.
- **Legal standing of on-chain records.** Can a register and contract notes rendered by the contract count as the fund's official books? Sandbox regimes such as the EU DLT Pilot Regime and regulators in the UAE are natural places to test this [3].
- **Runs and gates.** The ECB points to first-mover advantages when redemptions are instant [4]. Simulation could compare gate designs under stress before they are written into code.
- **Bounded AI agents.** Our agent can only recommend. Measuring its false-positive and false-negative rates against human decisions, and designing accountability when agents act, is open work [8].
- **Changing rules.** Regulation changes, while published code should not change silently. Notice periods and investor-visible upgrades need a formal treatment.

## Try it yourself

- Demo video: https://youtu.be/4RILIMAJi90
- Code, step-by-step guide and evidence: https://github.com/brilliantnodes/charterbook
- Live fund: https://onyx.testnets.gno.land/r/g1thug63es793ckaw63l2704qzp3a92y58kekda0/charterbook15/fund

In the sandbox fund you can claim test dollars, ask to be screened and subscribe. About ten minutes later you can read your own contract note on chain.

## References

1. Szabo, N. (1997). Formalizing and securing relationships on public networks. *First Monday*, 2(9). https://firstmonday.org/ojs/index.php/fm/article/view/548
2. Lessig, L. (1999). *Code and Other Laws of Cyberspace*. Basic Books.
3. IOSCO (2026). *Tokenization of Financial Assets: 2026 Monitoring Report* (FR/06/26). https://www.iosco.org/library/pubdocs/pdf/IOSCOPD832.pdf
4. Born, A., Grill, M., Lambert, C., Schöller, V., Staunton, D. and Tskhakaya, A. (2026). Tokenised money market funds: new technology, familiar risks? *ECB Macroprudential Bulletin*, 33. https://www.ecb.europa.eu/press/financial-stability-publications/macroprudential-bulletin/html/ecb.mpbu202604_04.en.html
5. Kwon, J. (2025). Gno.land, the first logoverse. gno.land blog. https://gno.land/r/gnoland/blog:p/gnoland-the-first-logoverse
6. gno.land documentation (2026). Proof of Contribution. https://docs.gno.land/concepts/proof-of-contribution
7. ERC-3643: T-REX, token for regulated exchanges. Ethereum Request for Comments. https://eips.ethereum.org/EIPS/eip-3643
8. Werbach, K. and Cornell, N. (2017). Contracts ex machina. *Duke Law Journal*, 67(2), 313–382.
9. Atzei, N., Bartoletti, M. and Cimoli, T. (2017). A survey of attacks on Ethereum smart contracts. In *Principles of Security and Trust (POST 2017)*, LNCS 10204, Springer.

*Built by Brilliant Nodes, on gno.land.*
