package fund

import (
	"testing"

	"gno.land/r/cbtest/charterbook/tusd"
)

// The manager never moves money alone: every investment payment needs the
// reviewer's countersignature, and goes only to the instrument's address.
func TestOutflowNeedsTwoKeys(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	before := tusd.BalanceOf(tNoteX)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeOutflow(cross(cur), "NOTE-X", 5_000*u)
	eq(t, "nothing paid on one key", tusd.BalanceOf(tNoteX), before)
	mustPanicWith(t, "valuation reviewer only", func() { ApproveOutflow(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "valuation reviewer only", func() { ApproveOutflow(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), id)
	eq(t, "paid to the listed address", tusd.BalanceOf(tNoteX), before+5_000*u)
	eq(t, "cash book", bookCash, 25_000*u)
	eq(t, "instrument book", getInstrument("NOTE-X").book, 5_000*u)
	mustPanicWith(t, "outflow is closed", func() { ApproveOutflow(cross(cur), id) })
}

func TestOnlyTheManagerProposesOutflows(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	for _, r := range []address{tReviewer, tAdmin, tOfficer} {
		testing.SetRealm(testing.NewUserRealm(r))
		mustPanicWith(t, "manager only", func() { ProposeOutflow(cross(cur), "NOTE-X", u) })
	}
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "unknown instrument", func() { ProposeOutflow(cross(cur), "ZZZ", u) })
	mustPanicWith(t, "amount out of range", func() { ProposeOutflow(cross(cur), "NOTE-X", 0) })
}

func TestOutflowNeedsASettledNAV(cur realm, t *testing.T) {
	freshFund(cur)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeOutflow(cross(cur), "NOTE-X", u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "no settled NAV yet", func() { ApproveOutflow(cross(cur), id) })
}

func TestOutflowPeriodCap(cur realm, t *testing.T) {
	fundedTo3(cur, t) // last NAV 30,000: cap 65% = 19,500 a period
	testing.SetRealm(testing.NewUserRealm(tManager))
	a := ProposeOutflow(cross(cur), "NOTE-X", 12_000*u)
	b := ProposeOutflow(cross(cur), "BILL-Y", 8_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), a)
	mustPanicWith(t, "outflow cap", func() { ApproveOutflow(cross(cur), b) })
}

func TestOutflowConcentrationLimit(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	a := ProposeOutflow(cross(cur), "NOTE-X", 19_501*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanic(t, "above 65% in one instrument", func() { ApproveOutflow(cross(cur), a) })
}

func TestOutflowValidOnlyInItsPeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeOutflow(cross(cur), "NOTE-X", u)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "proposed in an earlier period", func() { ApproveOutflow(cross(cur), id) })
}

func TestCancelOutflowEitherKey(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	a := ProposeOutflow(cross(cur), "NOTE-X", u)
	b := ProposeOutflow(cross(cur), "NOTE-X", u)
	CancelOutflow(cross(cur), a)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	CancelOutflow(cross(cur), b)
	mustPanicWith(t, "outflow is closed", func() { ApproveOutflow(cross(cur), a) })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "manager or valuation reviewer only", func() { CancelOutflow(cross(cur), a) })
}

func TestReceiptNeedsTwoKeysAndTheMoney(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	out := ProposeOutflow(cross(cur), "NOTE-X", 10_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveOutflow(cross(cur), out)
	// The note pays 4,000 back into the fund's cash account.
	testing.SetRealm(testing.NewUserRealm(tNoteX))
	tusd.Transfer(cross(cur), cashAddr(), 4_000*u)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeReceipt(cross(cur), "NOTE-X", 4_000*u)
	eq(t, "nothing counted on one key", bookCash, 20_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveReceipt(cross(cur), id)
	eq(t, "cash book", bookCash, 24_000*u)
	eq(t, "note book lowered", getInstrument("NOTE-X").book, 6_000*u)
	mustPanicWith(t, "receipt is closed", func() { ApproveReceipt(cross(cur), id) })
}

func TestReceiptRefusedWithoutTheMoney(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	id := ProposeReceipt(cross(cur), "OTHER", 10_000_000*u)
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "does not hold this amount", func() { ApproveReceipt(cross(cur), id) })
}

func TestReceiptRefusedWithNoOwners(cur realm, t *testing.T) {
	freshFund(cur) // no shares, no register
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "stray refund", func() { ProposeReceipt(cross(cur), "OTHER", u) })
}

func TestExpenseAdministratorProposesReviewerPays(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	before := tusd.BalanceOf(tAuditPay)
	testing.SetRealm(testing.NewUserRealm(tManager))
	mustPanicWith(t, "administrator only", func() { ProposeExpense(cross(cur), "AUDIT", u, "audit-2026") })
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	mustPanicWith(t, "unknown service provider", func() { ProposeExpense(cross(cur), "NOBODY", u, "x") })
	id := ProposeExpense(cross(cur), "AUDIT", 500*u, "audit-2026")
	mustPanicWith(t, "valuation reviewer only", func() { ApproveExpense(cross(cur), id) })
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	ApproveExpense(cross(cur), id)
	eq(t, "paid to the listed provider", tusd.BalanceOf(tAuditPay), before+500*u)
	eq(t, "cash book", bookCash, 29_500*u)
}

func TestExpenseNotMoreThanFreeCash(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tAdmin))
	id := ProposeExpense(cross(cur), "AUDIT", 30_001*u, "too-much")
	testing.SetRealm(testing.NewUserRealm(tReviewer))
	mustPanicWith(t, "not enough cash", func() { ApproveExpense(cross(cur), id) })
}

func TestProposalLimitPerPeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	for i := int64(0); i < MaxProposalsPerPeriod; i++ {
		ProposeOutflow(cross(cur), "NOTE-X", u)
	}
	mustPanicWith(t, "too many proposals", func() { ProposeOutflow(cross(cur), "NOTE-X", u) })
}
