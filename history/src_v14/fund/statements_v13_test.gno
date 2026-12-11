package fund

import (
	"strings"
	"testing"
	"time"
)

// Monthly statements (v13): the same contract notes as the annual statement,
// for one calendar month (UTC), at statement/<holder>/<year>/<month>.

func ymOf(unix int64) (string, string) {
	tm := time.Unix(unix, 0).UTC()
	return tm.Format("2006"), tm.Format("01")
}

func TestMonthlyStatementForTheCurrentMonth(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	y, m := ymOf(now())
	ms := Render("statement/" + a.String() + "/" + y + "/" + m)
	contains(t, "title", ms, "Monthly statement "+y+"-"+m)
	contains(t, "note row", ms, "| Subscription |")
	contains(t, "subscribed", ms, "Subscribed in the month: 20,000.000000 tUSD")
	contains(t, "received", ms, "Received in the month (paid or set aside): 0.000000 tUSD")
	contains(t, "holding so far", ms, "Holding so far (the month is not over): 200.000000 shares")
	contains(t, "value so far", ms, "20,000.000000 tUSD")
	contains(t, "tax line", ms, "Tax treatment depends on your country")
	// "1" and "01" are the same month
	short := strings.TrimPrefix(m, "0")
	eq(t, "one-digit month", boolInt(Render("statement/"+a.String()+"/"+y+"/"+short) == ms), 1)
	// the annual statement of the same year shows the same notes
	contains(t, "annual", Render("statement/"+a.String()+"/"+y), "Subscribed in the year: 20,000.000000 tUSD")
	contains(t, "notes page links both", Render("notes/"+a.String()), "Monthly statement:")
}

func TestMonthlyStatementsSplitByMonth(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	first := now()
	y1, m1 := ymOf(first)
	skipDays(40) // into a later calendar month
	subscribeApproved(cur, a, 1)
	runPeriod(cur, t, marks(0, 0))
	y2, m2 := ymOf(now())
	isTrue(t, "a later month", y2+m2 > y1+m1)

	s1 := Render("statement/" + a.String() + "/" + y1 + "/" + m1)
	contains(t, "month 1 subscription", s1, "Subscribed in the month: 20,000.000000 tUSD")
	contains(t, "month 1 is over", s1, "Holding at the month end: 200.000000 shares")
	contains(t, "month 1 value at period 1", s1, "(100.000000 tUSD per share): 20,000.000000 tUSD")
	notContains(t, "month 1 leaves out the later note", s1, "| 10,000.000000 |")

	s2 := Render("statement/" + a.String() + "/" + y2 + "/" + m2)
	contains(t, "month 2 subscription", s2, "Subscribed in the month: 10,000.000000 tUSD")
	contains(t, "month 2 holding carries month 1", s2, "Holding so far (the month is not over): "+fmtAmt(shares(a))+" shares")
	notContains(t, "month 2 leaves out the earlier note", s2, "| 20,000.000000 |")

	if y1 == y2 {
		contains(t, "annual has both", Render("statement/"+a.String()+"/"+y1), "Subscribed in the year: 30,000.000000 tUSD")
	}

	// the month before the first note
	tm := time.Unix(first, 0).UTC()
	prev := time.Date(tm.Year(), tm.Month(), 1, 0, 0, 0, 0, time.UTC).AddDate(0, -1, 0)
	before := Render("statement/" + a.String() + "/" + prev.Format("2006") + "/" + prev.Format("01"))
	eq(t, "no notes before", boolInt(before == "no contract notes for this holder up to that month"), 1)
}

func TestMonthlyStatementRefusesBadInput(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	y, _ := ymOf(now())
	base := "statement/" + a.String() + "/" + y + "/"
	for p, want := range map[string]string{
		base + "13":  "invalid month",
		base + "0":   "invalid month",
		base + "ab":  "invalid month",
		base + "012": "invalid month",
		base + "-1":  "invalid month",
		base + "1/2": "invalid holder or year",
		"statement/" + a.String() + "/1999/01": "invalid year",
	} {
		out := Render(p)
		eq(t, p, boolInt(out == want), 1)
	}
}

func TestMonthlyStatementForANomineeSubAccount(cur realm, t *testing.T) {
	path := nomineeFund(cur)
	testing.SetRealm(testing.NewCodeRealm(path))
	SubscribeFor(cross(cur), subA, Lot)
	runPeriod(cur, t, marks(0, 0))
	y, m := ymOf(now())
	ms := Render("statement/sub/" + subA + "/" + y + "/" + m)
	contains(t, "sub-account title", ms, "Monthly statement "+y+"-"+m)
	contains(t, "register address, not a wallet", ms, subAccountAddr(subA).String())
	contains(t, "sub-account subscription", ms, "Subscribed in the month: 10,000.000000 tUSD")
	contains(t, "sub-account holding", ms, "100.000000 shares")
}

func TestDecemberStatementEndsAtTheNewYear(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	y, _ := ymOf(now())
	// December of a year before the fund launched: no notes yet.
	prior := Render("statement/" + a.String() + "/2001/12")
	eq(t, "nothing before launch", boolInt(prior == "no contract notes for this holder up to that month"), 1)
	// December of the current year ends at 1 January next year (UTC), so it
	// covers the year's last notes; it opens as a page either way.
	dec := Render("statement/" + a.String() + "/" + y + "/12")
	contains(t, "december opens", dec, "Monthly statement "+y+"-12")
}
