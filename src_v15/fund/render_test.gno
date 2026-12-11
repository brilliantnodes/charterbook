package fund

import (
	"strings"
	"testing"
)

func TestEveryPageHasTheTestBanner(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	for _, p := range []string{"", "terms", "memorandum", "desk", "trail", "history", "lists"} {
		out := Render(p)
		contains(t, "banner on "+p, out, "Test deployment on the Onyx testnet")
		contains(t, "nav on "+p, out, "[Trail]")
	}
}

func TestUnknownPathsAndPages(cur realm, t *testing.T) {
	freshFund(cur)
	if Render("nowhere") != "404" {
		t.Errorf("unknown page")
	}
	if Render("trail/0") != "invalid page" || Render("trail/x") != "invalid page" {
		t.Errorf("bad page numbers")
	}
	if Render("a/b/c") != "404" {
		t.Errorf("too deep")
	}
	if Render("trail/99") != "invalid page" {
		t.Errorf("beyond the last page")
	}
}

func TestMemorandumHashIsShownAndStable(cur realm, t *testing.T) {
	freshFund(cur)
	h := memorandumHash()
	eq(t, "64 hex", int64(len(h)), 64)
	contains(t, "factsheet shows the hash", Render(""), h)
	contains(t, "memorandum page", Render("memorandum"), "12. Wind-down and closure")
	if memorandumHash() != h {
		t.Errorf("hash must not change")
	}
}

// Memorandum v13.0 has this SHA-256 (v12.0, live on Onyx, had acef2600...; v11.0 had 30a1c428...).
// A change to any section changes it, and must be a new version.
func TestMemorandumHashIsPinned(cur realm, t *testing.T) {
	eq(t, "match", boolInt(memorandumHash() == "2d7e7d4ebc4b9fcbe540c6e705f1a663a472750cf6179565915e0074b2203ddc"), 1)
	eq(t, "version", boolInt(MemoVersion == "14.0"), 1)
}

func TestTermsPageShowsTheEnforcedFigures(cur realm, t *testing.T) {
	freshFund(cur)
	tp := Render("terms")
	for _, want := range []string{"10,000", "1.50%", "20.00%", "NOTE-X", "BILL-Y", "AUDIT"} {
		contains(t, "terms "+want, tp, want)
	}
}

func TestTrailPagesNewestFirst(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	first := Render("trail")
	contains(t, "page 1", first, "Page 1 of")
	i := strings.Index(plain(first), "Period 1 settled")
	j := strings.Index(plain(first), "Subscription #1 approved")
	isTrue(t, "newest first", i >= 0 && j >= 0 && i < j)
}

func TestContractNotesAndStatement(cur realm, t *testing.T) {
	a, _ := fundedTo3(cur, t)
	eq(t, "two notes", NoteCount(), 2)
	n := Render("notes/" + a.String())
	contains(t, "subscription note", n, "Subscription")
	contains(t, "amount", n, "20,000.000000")
	contains(t, "tax line", n, "Tax treatment depends on your country")
	contains(t, "single note", Render("note/1"), "Subscription")
	st := Render("statement/" + a.String() + "/" + yearOf(now()))
	contains(t, "statement", st, "Subscribed in the year: 20,000.000000 tUSD")
	contains(t, "holding at year end", st, "200.000000 shares")
}

func TestNotePagesRefuseBadInput(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	for _, p := range []string{"note/0", "note/x", "note/99", "notes/not-an-address", "statement/" + tOfficer.String() + "/abc"} {
		out := Render(p)
		if strings.Contains(out, "| Subscription |") {
			t.Errorf("%s should not list notes", p)
		}
	}
}

func TestHistoryShowsEachPeriod(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	skipDays(30)
	runPeriod(cur, t, marks(0, 0))
	h := Render("history")
	contains(t, "period 2", h, "| 2 |")
	contains(t, "period 1", h, "| 1 |")
}

func TestDeskListsOpenProposals(cur realm, t *testing.T) {
	fundedTo3(cur, t)
	testing.SetRealm(testing.NewUserRealm(tManager))
	ProposeOutflow(cross(cur), "NOTE-X", 1_234*u)
	d := Render("desk")
	contains(t, "desk shows the outflow", d, "1,234.000000")
}

func TestListsPageWithoutSnapshots(cur realm, t *testing.T) {
	freshFund(cur)
	l := Render("lists")
	contains(t, "every list named", l, "UN Security Council Consolidated List")
	contains(t, "not yet recorded", l, "not yet recorded")
	notContains(t, "no investor data", l, "g1")
}

func TestFactsheetNamesTheOracles(cur realm, t *testing.T) {
	freshFund(cur)
	f := Render("")
	for _, a := range []address{tOfficer, tAdmin, tReviewer, tManager, tAuditor} {
		contains(t, "oracle "+a.String(), f, a.String())
	}
}

func boolInt(b bool) int64 {
	if b {
		return 1
	}
	return 0
}
