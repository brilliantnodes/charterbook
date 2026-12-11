package fund

import (
	"strings"
	"testing"
)

// v14: requests for eligibility, the screening step enforced and on the
// trail, replacing a role holder's key, and the desk note.

// ---- requests for eligibility ----

func TestRequestEligibilityQueuesAndClosesOnDecision(cur realm, t *testing.T) {
	freshFund(cur)
	w1, w2 := newAddr("req1"), newAddr("req2")
	testing.SetRealm(testing.NewUserRealm(w1))
	eq(t, "first request", RequestEligibility(cross(cur)), 1)
	mustPanicWith(t, "already asked", func() { RequestEligibility(cross(cur)) })
	testing.SetRealm(testing.NewUserRealm(w2))
	eq(t, "second request", RequestEligibility(cross(cur)), 2)
	eq(t, "queue, oldest first", boolInt(OpenRequests(10) == w1.String()+","+w2.String()), 1)
	eq(t, "queue limited", boolInt(OpenRequests(1) == w1.String()), 1)
	isTrue(t, "open", RequestOpen(w1))
	contains(t, "trail names no wallet", Render("trail"), "A wallet asked to be screened (request #1).")
	notContains(t, "trail names no wallet", Render("trail"), w1.String())
	contains(t, "factsheet count", Render(""), "Wallets waiting for a compliance decision: 2")
	// the agent screens, the officer decides: the request closes
	eligible(cur, w1)
	isTrue(t, "closed after the decision", !RequestOpen(w1))
	eq(t, "queue now", boolInt(OpenRequests(10) == w2.String()), 1)
	// an eligible wallet cannot ask again
	testing.SetRealm(testing.NewUserRealm(w1))
	mustPanicWith(t, "already eligible", func() { RequestEligibility(cross(cur)) })
	// a not-eligible decision also closes the request; the wallet may ask again
	screened(w2)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	DecideWallet(cross(cur), w2, false, 30, commit)
	isTrue(t, "closed", !RequestOpen(w2))
	testing.SetRealm(testing.NewUserRealm(w2))
	eq(t, "asks again", RequestEligibility(cross(cur)), 3)
	WithdrawEligibilityRequest(cross(cur))
	isTrue(t, "withdrawn", !RequestOpen(w2))
	mustPanicWith(t, "no open request", func() { WithdrawEligibilityRequest(cross(cur)) })
}

func TestRequestEligibilityRefusals(cur realm, t *testing.T) {
	configureFund(cur)
	w := newAddr("early")
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "not launched", func() { RequestEligibility(cross(cur)) })
	freshFund(cur)
	for _, role := range []address{tManager, tAdmin, tReviewer, tOfficer, tAuditor, tDeployer} {
		testing.SetRealm(testing.NewUserRealm(role))
		mustPanicWith(t, "role holders cannot invest", func() { RequestEligibility(cross(cur)) })
	}
	r := newAddr("restricted")
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	Restrict(cross(cur), r, commit)
	testing.SetRealm(testing.NewUserRealm(r))
	mustPanicWith(t, "restricted", func() { RequestEligibility(cross(cur)) })
	// closed to subscriptions: no requests either
	testing.SetRealm(testing.NewUserRealm(tManager))
	CloseSubscriptions(cross(cur))
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanic(t, "closed to subscriptions", func() { RequestEligibility(cross(cur)) })
}

func TestRequestThenSubscribeEndToEnd(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("judge")
	fundWallet(cur, w)
	testing.SetRealm(testing.NewUserRealm(w))
	mustPanicWith(t, "not eligible", func() { Subscribe(cross(cur), Lot) })
	RequestEligibility(cross(cur))
	eligible(cur, w) // the desk: agent screening, then the officer
	id := subscribeApproved(cur, w, 1)
	eq(t, "subscription placed", id, 1)
	runPeriod(cur, t, marks(0, 0))
	contains(t, "contract note", Render("notes/"+w.String()), "Subscription")
}

// ---- screening enforced and on the trail ----

func TestDecideWalletNeedsAScreening(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("unscreened")
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "no agent screening on file", func() { DecideWallet(cross(cur), w, true, 30, commit) })
	// the override needs an allowed reason, and is counted apart
	mustPanicWith(t, "reason code not allowed", func() { DecideWalletUnscreened(cross(cur), w, true, 30, commit, "because") })
	DecideWalletUnscreened(cross(cur), w, true, 30, commit, "agent-unavailable")
	ok, _, _ := WalletStatus(w)
	isTrue(t, "eligible", ok)
	eq(t, "counted unscreened", walletsUnscreened, 1)
	eq(t, "none screened", walletsScreened, 0)
	contains(t, "trail says why", Render("trail"), "without an agent screening (agent-unavailable)")
	// the override is the officer's alone
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "compliance officer only", func() { DecideWalletUnscreened(cross(cur), newAddr("x"), true, 30, commit, "agent-unavailable") })
	// a screened decision says so on the trail
	v := newAddr("screened")
	eligible(cur, v)
	contains(t, "trail after screening", Render("trail"), "after the agent's screening")
	eq(t, "counted screened", walletsScreened, 1)
}

func TestScreeningIsUsedOncePerDecision(cur realm, t *testing.T) {
	freshFund(cur)
	w := newInvestor(cur, "w")
	// the screening was spent on the first decision: a new decision needs a new screening
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "no agent screening on file", func() { DecideWallet(cross(cur), w, false, 30, commit) })
}

func TestRecommendWalletStillNeedsTheAgentSession(cur realm, t *testing.T) {
	freshFund(cur)
	w := newAddr("w")
	for _, signer := range []address{tOfficer, tManager, w} {
		testing.SetRealm(testing.NewUserRealm(signer))
		mustPanicWith(t, "session key required", func() { RecommendWallet(cross(cur), w, commit) })
	}
}

// ---- replacing a role holder's key ----

func TestRoleChangeWithNotice(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	SetCrystalliseMinDays(cross(cur), 0)
	SetRoleChangeNoticeDays(cross(cur), 7)
	Launch(cross(cur))
	newRev := newAddr("new-reviewer")
	// the reviewer cannot propose or approve its own replacement
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "its own replacement", func() { ProposeRoleChange(cross(cur), "reviewer", newRev) })
	// investors and outsiders cannot propose
	testing.SetRealm(testing.NewUserRealm(newAddr("outsider")))
	mustPanicWith(t, "compliance officer only", func() { ProposeRoleChange(cross(cur), "reviewer", newRev) })
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "role must be", func() { ProposeRoleChange(cross(cur), "king", newRev) })
	mustPanicWith(t, "its own address", func() { ProposeRoleChange(cross(cur), "reviewer", tOfficer) })
	seq := ProposeRoleChange(cross(cur), "reviewer", newRev)
	eq(t, "first role change", seq, 1)
	mustPanicWith(t, "is pending", func() { ProposeRoleChange(cross(cur), "auditor", newAddr("a")) })
	contains(t, "trail", Render("trail"), "Role change #1 proposed: the reviewer's key to be replaced by "+newRev.String())
	contains(t, "factsheet", Render(""), "waiting for a second role holder's approval")
	// the proposer cannot approve; the reviewer cannot approve
	mustPanicWith(t, "cannot approve its own proposal", func() { ApproveRoleChange(cross(cur), seq) })
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "its own replacement", func() { ApproveRoleChange(cross(cur), seq) })
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "no such pending role change", func() { ApproveRoleChange(cross(cur), 2) })
	ApproveRoleChange(cross(cur), seq)
	mustPanicWith(t, "already approved", func() { ApproveRoleChange(cross(cur), seq) })
	contains(t, "factsheet after approval", Render(""), "approved, effective from")
	// not before the notice period
	testing.SetRealm(testing.NewUserRealm(newAddr("anyone")))
	mustPanicWith(t, "notice period has not passed", func() { CompleteRoleChange(cross(cur), seq) })
	isTrue(t, "old reviewer still in place", reviewer == tReviewer)
	skipDays(8)
	CompleteRoleChange(cross(cur), seq)
	isTrue(t, "new reviewer", reviewer == newRev)
	contains(t, "trail done", Render("trail"), "Role change #1 done: the reviewer is now "+newRev.String())
	eq(t, "nothing pending", boolInt(PendingRoleChange() == ""), 1)
	// the old reviewer's key no longer counts; the new one does
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	CutOff(cross(cur))
	pid := ProposeNAV(cross(cur), marks(0, 0), commit)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "reviewer only", func() { ApproveNAV(cross(cur), pid, false) })
	testing.SetRealm(testing.NewUserRealm(newRev))
	ApproveNAV(cross(cur), pid, false)
}

func TestRoleChangeWithoutNoticeAndOfficerReplacement(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	SetCrystalliseMinDays(cross(cur), 0)
	SetRoleChangeNoticeDays(cross(cur), 0)
	Launch(cross(cur))
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	session := newAddr("agent-session")
	RegisterAgentSession(cross(cur), session, now()+86400)
	newOff := newAddr("new-officer")
	testing.SetRealm(testing.NewUserRealm(tManager))
	seq := ProposeRoleChange(cross(cur), "compliance officer", newOff)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	ApproveRoleChange(cross(cur), seq)
	isTrue(t, "new officer at once", officer == newOff)
	isTrue(t, "agent session dropped", agentSession == "")
	contains(t, "trail", Render("trail"), "no longer registered")
	// the new officer decides; the old one is refused
	w := newAddr("w")
	screened(w)
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "compliance officer only", func() { DecideWallet(cross(cur), w, true, 30, commit) })
	testing.SetRealm(testing.NewUserRealm(newOff))
	DecideWallet(cross(cur), w, true, 30, commit)
}

func TestRoleChangeWithdrawAndAddressRules(cur realm, t *testing.T) {
	freshFund(cur)
	inv := newInvestor(cur, "inv")
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "an investor cannot hold a role", func() { ProposeRoleChange(cross(cur), "auditor", inv) })
	mustPanicWith(t, "fund's own accounts", func() { ProposeRoleChange(cross(cur), "auditor", escrowAddr()) })
	mustPanicWith(t, "the deployer", func() { ProposeRoleChange(cross(cur), "auditor", tDeployer) })
	mustPanicWith(t, "instrument's payment address", func() { ProposeRoleChange(cross(cur), "auditor", tNoteX) })
	mustPanicWith(t, "only its own fee", func() { ProposeRoleChange(cross(cur), "auditor", tBankPay) })
	// the AUDIT provider's address may become the auditor
	seq := ProposeRoleChange(cross(cur), "auditor", tAuditPay)
	// only the proposer or the approver may withdraw
	testing.SetRealm(testing.NewUserRealm(tOfficer))
	mustPanicWith(t, "only the proposer or the approver", func() { WithdrawRoleChange(cross(cur), seq) })
	testing.SetRealm(testing.NewUserRealm(tManager))
	WithdrawRoleChange(cross(cur), seq)
	eq(t, "withdrawn", boolInt(PendingRoleChange() == ""), 1)
	contains(t, "trail", Render("trail"), "Role change #1 withdrawn.")
	// session keys are refused
	contains(t, "terms row", Render("terms"), "Replacing a role holder's key")
}

func TestRoleChangeNoticeDaysSetBeforeLaunchOnly(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "0 to 90", func() { SetRoleChangeNoticeDays(cross(cur), 91) })
	SetRoleChangeNoticeDays(cross(cur), 14)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "deployer only", func() { SetRoleChangeNoticeDays(cross(cur), 1) })
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	Launch(cross(cur))
	mustPanicWith(t, "not allowed in state", func() { SetRoleChangeNoticeDays(cross(cur), 1) })
	contains(t, "terms shows it", Render("terms"), "after 14 days' notice")
}

// ---- desk note ----

func TestDeskNote(cur realm, t *testing.T) {
	configureFund(cur)
	testing.SetRealm(testing.NewUserRealm(tDeployer))
	mustPanicWith(t, "plain text only", func() { SetDeskNote(cross(cur), "[click](http://x)") })
	mustPanicWith(t, "at most 300", func() { SetDeskNote(cross(cur), strings.Repeat("a", 301)) })
	SetDeskNote(cross(cur), "Sandbox: every role here is run by a script so you can try the fund.")
	Launch(cross(cur))
	h := Render("")
	contains(t, "factsheet note on its own line, before the text", h, "\n> **Sandbox: every role here is run by a script so you can try the fund.**\n\nA demonstration fund")
	mustPanicWith(t, "not allowed in state", func() { SetDeskNote(cross(cur), "later") })
}

func TestFactsheetInvestSteps(cur realm, t *testing.T) {
	freshFund(cur)
	h := Render("")
	contains(t, "faucet step", h, "claim 100,000 tUSD from the faucet")
	contains(t, "request step", h, "$help&func=RequestEligibility")
	contains(t, "notes step", h, ":notes/<your wallet>")
	notContains(t, "no oracle jargon", h, "## Oracles")
}
