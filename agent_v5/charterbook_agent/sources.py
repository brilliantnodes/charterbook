"""The public sanctions lists the screening agent uses.

Codes match the fund realm's list codes (lists.gno). Only official sources.
No list data is kept in the repository; files are downloaded before each run.
"""

# The EU publishes this token in the public download link on its own site.
EU_PUBLIC_TOKEN = "dG9rZW4tMjAxNw"

LISTS = [
    {
        "code": "UN",
        "name": "UN Security Council Consolidated List",
        "url": "https://scsanctions.un.org/resources/xml/en/consolidated.xml",
        "file": "UN.xml",
        "parser": "un",
    },
    {
        "code": "AE-LTL",
        "name": "UAE Local Terrorist List",
        # Linked as "Local Terrorist List" on https://www.uaeiec.gov.ae/en-us/un-page
        "page": "https://www.uaeiec.gov.ae/en-us/un-page",
        "link_text": "Local Terrorist List",
        "file": "AE-LTL.pdf",
        "parser": "uae_pdf",
    },
    {
        "code": "US-SDN",
        "name": "OFAC Specially Designated Nationals List",
        "url": "https://sanctionslistservice.ofac.treas.gov/api/PublicationPreview/exports/SDN.XML",
        "file": "US-SDN.xml",
        "parser": "ofac",
    },
    {
        "code": "US-CONS",
        "name": "OFAC Consolidated (non-SDN) List",
        "url": "https://sanctionslistservice.ofac.treas.gov/api/PublicationPreview/exports/CONSOLIDATED.XML",
        "file": "US-CONS.xml",
        "parser": "ofac",
    },
    {
        "code": "EU-FSF",
        "name": "EU Financial Sanctions Files (consolidated list)",
        "url": "https://webgate.ec.europa.eu/fsd/fsf/public/files/xmlFullSanctionsList_1_1/content?token=" + EU_PUBLIC_TOKEN,
        "file": "EU-FSF.xml",
        "parser": "eu",
    },
    {
        "code": "UK-SL",
        "name": "UK Sanctions List",
        # The OFSI Consolidated List closed on 28 Jan 2026 and is not used.
        "url": "https://sanctionslist.fcdo.gov.uk/docs/UK-Sanctions-List.xml",
        "file": "UK-SL.xml",
        "parser": "uk",
    },
]

CODES = [l["code"] for l in LISTS]

# Fewest entries a real file may parse to (review I6: a list whose format
# changed would parse to nothing and still be fingerprinted as screened).
# About 60-80% of the counts read on 28 Nov 2026.
MIN_ENTRIES = {"UN": 800, "AE-LTL": 200, "US-SDN": 15000, "US-CONS": 300, "EU-FSF": 5000, "UK-SL": 5000}

# Fewest names (with aliases) a real file may parse to (review 2, m6: a
# renamed alias element kept the entries but lost half the names). About 70%
# of the counts read on 28 Nov 2026: UN 3,752, AE-LTL 370, US-SDN 44,326,
# US-CONS 1,676, EU-FSF 30,929, UK-SL 15,835.
MIN_NAMES = {"UN": 2600, "AE-LTL": 250, "US-SDN": 31000, "US-CONS": 1150, "EU-FSF": 21500, "UK-SL": 11000}


def by_code(code):
    for l in LISTS:
        if l["code"] == code:
            return l
    raise KeyError(code)
