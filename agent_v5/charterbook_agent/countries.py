"""Country names to ISO 3166-1 alpha-2 codes, for nationality checks.

Nationalities are compared by code, exactly (review I4: comparing names by
substring made "Republic of Korea" match North Korea, Niger match Nigeria).
A name not in this table gives no code, and the check says "unknown".
"""
import re
import unicodedata

_T = """
AF Afghanistan|Afghan
AL Albania|Albanian
DZ Algeria|Algerian
AD Andorra
AO Angola|Angolan
AG Antigua and Barbuda
AR Argentina|Argentine|Argentinian
AM Armenia|Armenian
AU Australia|Australian
AT Austria|Austrian
AZ Azerbaijan|Azerbaijani
BS Bahamas|The Bahamas
BH Bahrain|Bahraini
BD Bangladesh|Bangladeshi
BB Barbados
BY Belarus|Belarusian|Byelorussia
BE Belgium|Belgian
BZ Belize
BJ Benin
BT Bhutan
BO Bolivia|Plurinational State of Bolivia|Bolivia (Plurinational State of)|Bolivian
BA Bosnia and Herzegovina|Bosnia-Herzegovina|Bosnia|Bosnian and Herzegovinian|Bosnian
BW Botswana
BR Brazil|Brazilian
BN Brunei|Brunei Darussalam
BG Bulgaria|Bulgarian
BF Burkina Faso
BI Burundi
CV Cabo Verde|Cape Verde
KH Cambodia|Cambodian
CM Cameroon|Cameroonian
CA Canada|Canadian
CF Central African Republic|CAR
TD Chad|Chadian
CL Chile|Chilean
CN China|People's Republic of China|PRC|Chinese
CO Colombia|Colombian
KM Comoros
CG Congo|Republic of the Congo|Congo-Brazzaville|Republic of Congo|Congo, Republic of the|Congo (Brazzaville)
CD Democratic Republic of the Congo|DR Congo|DRC|Congo, Democratic Republic of the|Congo-Kinshasa|Democratic Republic of Congo|Zaire|Congo (Democratic Republic)|Congo, Democratic Republic|Congo (Kinshasa)
CR Costa Rica
CI Cote d'Ivoire|Ivory Coast|Cote d Ivoire|Ivorian
HR Croatia|Croatian
CU Cuba|Cuban
CY Cyprus|Cypriot
CZ Czech Republic|Czechia|Czech
DK Denmark|Danish
DJ Djibouti
DM Dominica
DO Dominican Republic
EC Ecuador|Ecuadorian
EG Egypt|Egyptian
SV El Salvador
GQ Equatorial Guinea
ER Eritrea|Eritrean
EE Estonia|Estonian
SZ Eswatini|Swaziland
ET Ethiopia|Ethiopian
FJ Fiji
FI Finland|Finnish
FR France|French
GA Gabon
GM Gambia|The Gambia
GE Georgia|Georgian
DE Germany|German
GH Ghana|Ghanaian
GR Greece|Greek|Hellenic Republic
GD Grenada
GT Guatemala
GN Guinea|Guinean
GW Guinea-Bissau|Guinea Bissau
GY Guyana
HT Haiti|Haitian
HN Honduras
HK Hong Kong|Hong Kong SAR|Hong Kong, China
HU Hungary|Hungarian
IS Iceland|Icelandic
IN India|Indian
ID Indonesia|Indonesian
IR Iran|Islamic Republic of Iran|Iran (Islamic Republic of)|Iran, Islamic Republic of|Iranian
IQ Iraq|Iraqi
IE Ireland|Irish
IL Israel|Israeli
IT Italy|Italian
JM Jamaica|Jamaican
JP Japan|Japanese
JO Jordan|Jordanian
KZ Kazakhstan|Kazakh|Kazakhstani
KE Kenya|Kenyan
KI Kiribati
KP North Korea|Democratic People's Republic of Korea|Korea, Democratic People's Republic of|Korea (Democratic People's Republic of)|Korea, North|DPRK|North Korean
KR South Korea|Republic of Korea|Korea, Republic of|Korea (Republic of)|Korea, South|South Korean
XK Kosovo|Kosovar|Kosovan
KW Kuwait|Kuwaiti
KG Kyrgyzstan|Kyrgyz Republic|Kyrgyz
LA Laos|Lao People's Democratic Republic|Lao PDR|Lao|Laotian
LV Latvia|Latvian
LB Lebanon|Lebanese
LS Lesotho
LR Liberia|Liberian
LY Libya|Libyan|Libyan Arab Jamahiriya
LI Liechtenstein
LT Lithuania|Lithuanian
LU Luxembourg|Luxembourgish|Luxembourger
MO Macao|Macau
MG Madagascar
MW Malawi
MY Malaysia|Malaysian
MV Maldives
ML Mali|Malian
MT Malta|Maltese
MH Marshall Islands
MR Mauritania|Mauritanian
MU Mauritius
MX Mexico|Mexican
FM Micronesia|Federated States of Micronesia|Micronesia (Federated States of)
MD Moldova|Republic of Moldova|Moldovan
MC Monaco|Monegasque|Monacan
MN Mongolia|Mongolian
ME Montenegro|Montenegrin
MA Morocco|Moroccan
MZ Mozambique
MM Myanmar|Burma|Burmese
NA Namibia
NR Nauru
NP Nepal|Nepalese
NL Netherlands|The Netherlands|Holland|Dutch
NZ New Zealand|New Zealander
NI Nicaragua|Nicaraguan
NE Niger|Nigerien
NG Nigeria|Nigerian
MK North Macedonia|Macedonia|The former Yugoslav Republic of Macedonia|North Macedonia, The Republic of|Republic of North Macedonia|Macedonian
NO Norway|Norwegian
OM Oman|Omani
PK Pakistan|Pakistani
PW Palau
PS Palestine|State of Palestine|Palestinian Territories|Occupied Palestinian Territory|West Bank|Gaza|Palestinian|Region: Gaza|Gaza Strip
PA Panama|Panamanian
PG Papua New Guinea
PY Paraguay
PE Peru|Peruvian
PH Philippines|The Philippines|Filipino
PL Poland|Polish
PT Portugal|Portuguese
QA Qatar|Qatari
RO Romania|Romanian
RU Russia|Russian Federation|Russian
RW Rwanda|Rwandan
KN Saint Kitts and Nevis|St Kitts and Nevis
LC Saint Lucia|St Lucia
VC Saint Vincent and the Grenadines|St Vincent and the Grenadines
WS Samoa
SM San Marino
ST Sao Tome and Principe
SA Saudi Arabia|Saudi|Kingdom of Saudi Arabia|Saudi Arabian
SN Senegal|Senegalese
RS Serbia|Serbian
SC Seychelles
SL Sierra Leone
SG Singapore|Singaporean
SK Slovakia|Slovak Republic|Slovak
SI Slovenia|Slovenian
SB Solomon Islands
SO Somalia|Somali|Somalian
ZA South Africa|South African
SS South Sudan|Republic of South Sudan
ES Spain|Spanish
LK Sri Lanka|Sri Lankan|Sri Lankan
SD Sudan|Sudanese|Republic of the Sudan
SR Suriname
SE Sweden|Swedish
CH Switzerland|Swiss
SY Syria|Syrian Arab Republic|Syrian
TW Taiwan|Taiwan, Province of China|Chinese Taipei|Taiwanese
TJ Tajikistan|Tajik
TZ Tanzania|United Republic of Tanzania|Tanzanian
TH Thailand|Thai
TL Timor-Leste|East Timor
TG Togo
TO Tonga
TT Trinidad and Tobago
TN Tunisia|Tunisian
TR Turkey|Turkiye|Türkiye|Turkish
TM Turkmenistan|Turkmen
TV Tuvalu
UG Uganda|Ugandan
UA Ukraine|Ukrainian
AE United Arab Emirates|UAE|Emirati|Emirian
GB United Kingdom|UK|Great Britain|United Kingdom of Great Britain and Northern Ireland|British
US United States|United States of America|USA|US|American
UY Uruguay|Uruguayan
UZ Uzbekistan|Uzbek
VU Vanuatu
VA Holy See|Vatican|Vatican City
VE Venezuela|Bolivarian Republic of Venezuela|Venezuela (Bolivarian Republic of)|Venezuelan
VN Viet Nam|Vietnam|Vietnamese
YE Yemen|Yemeni
ZM Zambia
ZW Zimbabwe|Zimbabwean
PR Puerto Rico|Puerto Rican
CW Curacao|Curaçao
AW Aruba|Aruban
GL Greenland|Greenlandic
KY Cayman Islands|Caymanian
VG British Virgin Islands|Virgin Islands, British|BVI
JE Jersey
GG Guernsey
IM Isle of Man|Manx
GI Gibraltar
BM Bermuda|Bermudian
"""


def _key(s):
    s = unicodedata.normalize("NFKD", s or "")
    s = "".join(c for c in s if not unicodedata.combining(c)).lower()
    s = s.replace("'", "").replace("’", "")
    return " ".join(re.sub(r"[^a-z0-9]+", " ", s).split())


# ISO 3166-1 alpha-3 codes, as printed on passports (review 3, m2).
_A3 = """AD AND AE ARE AF AFG AG ATG AL ALB AM ARM AO AGO AR ARG AT AUT AU AUS AZ AZE BA BIH BB BRB BD BGD BE BEL
BF BFA BG BGR BH BHR BI BDI BJ BEN BM BMU BN BRN BO BOL BR BRA BS BHS BT BTN BW BWA BY BLR BZ BLZ CA CAN
CD COD CF CAF CG COG CH CHE CI CIV CL CHL CM CMR CN CHN CO COL CR CRI CU CUB CV CPV CY CYP CZ CZE DE DEU
DJ DJI DK DNK DM DMA DO DOM DZ DZA EC ECU EE EST EG EGY ER ERI ES ESP ET ETH FI FIN FJ FJI FM FSM FR FRA
GA GAB GB GBR GD GRD GE GEO GG GGY GH GHA GI GIB GM GMB GN GIN GQ GNQ GR GRC GT GTM GW GNB GY GUY HK HKG
HN HND HR HRV HT HTI HU HUN ID IDN IE IRL IL ISR IM IMN IN IND IQ IRQ IR IRN IS ISL IT ITA JE JEY JM JAM
JO JOR JP JPN KE KEN KG KGZ KH KHM KI KIR KM COM KN KNA KP PRK KR KOR KW KWT KY CYM KZ KAZ LA LAO LB LBN
LC LCA LI LIE LK LKA LR LBR LS LSO LT LTU LU LUX LV LVA LY LBY MA MAR MC MCO MD MDA ME MNE MG MDG MH MHL
MK MKD ML MLI MM MMR MN MNG MO MAC MR MRT MT MLT MU MUS MV MDV MW MWI MX MEX MY MYS MZ MOZ NA NAM NE NER
NG NGA NI NIC NL NLD NO NOR NP NPL NR NRU NZ NZL OM OMN PA PAN PE PER PG PNG PH PHL PK PAK PL POL PS PSE
PT PRT PW PLW PY PRY QA QAT RO ROU RS SRB RU RUS RW RWA SA SAU SB SLB SC SYC SD SDN SE SWE SG SGP SI SVN
SK SVK SL SLE SM SMR SN SEN SO SOM SR SUR SS SSD ST STP SV SLV SY SYR SZ SWZ TD TCD TG TGO TH THA TJ TJK
TL TLS TM TKM TN TUN TO TON TR TUR TT TTO TV TUV TW TWN TZ TZA UA UKR UG UGA US USA UY URY UZ UZB VA VAT
VC VCT VE VEN VG VGB VN VNM VU VUT WS WSM XK XKX YE YEM ZA ZAF ZM ZMB ZW ZWE PR PRI CW CUW AW ABW GL GRL"""
ALPHA3 = {}
_t = _A3.split()
for _i in range(0, len(_t), 2):
    ALPHA3[_t[_i + 1]] = _t[_i]

NAMES = {}
CODES = set()
for _line in _T.strip().splitlines():
    _code, _names = _line.split(" ", 1)
    CODES.add(_code)
    for _n in _names.split("|"):
        NAMES[_key(_n)] = _code


# Answers that mean "not given" (review 2, m4: "NA" was read as Namibia).
NOT_GIVEN = {"na", "n a", "none", "unknown", "not known", "not available", "nil", "stateless"}


def not_given(s):
    """True for an empty nationality or one of the answers that mean "not given"."""
    return not (s or "").strip() or _key(s) in NOT_GIVEN


def code(s):
    """ISO alpha-2 code for a country name or code, or "" when unknown."""
    if not s:
        return ""
    t = s.strip()
    if _key(t) in NOT_GIVEN:
        return ""
    if len(t) == 2 and t.upper() in CODES:
        return t.upper()
    if len(t) == 3 and t.upper() in ALPHA3 and ALPHA3[t.upper()] in CODES:
        return ALPHA3[t.upper()]
    return NAMES.get(_key(t), "")


# The first English name of each code, for the memo.
FIRST = {}
for _line in _T.strip().splitlines():
    _code, _names = _line.split(" ", 1)
    FIRST.setdefault(_code, _names.split("|")[0])


# Arabic nationality and country words, as printed in the UAE list's
# nationality cell (agent review 4, m1). The PDF's text can come out with
# letter groups reordered by the right-to-left layout ("اتراإلما" for
# "اإلمارات"), so a cell is matched by its letters in any order: a whole-cell
# anagram of one of these words. A cell that matches none, or "-", gives no
# nationality.
_AR = """AE الإمارات|اإلمارات|الامارات|إماراتي|اماراتي|إماراتية
EG مصر|مصري|مصرية
QA قطر|قطري|قطرية
YE اليمن|يمني|يمنية
SO الصومال|صومالي|صومالية
LB لبنان|لبناني|لبنانية
LY ليبيا|ليبي|ليبية
AF أفغانستان|افغانستان|أفغاني|افغاني
IR إيران|ايران|إيراني|ايراني|إيرانية
NG نيجيريا|نيجيري|نيجيرية
JO الأردن|األردن|الاردن|أردني|اردني|أردنية
KW الكويت|كويتي|كويتية
BH البحرين|بحريني|بحرينية
SY سوريا|سورية|سوري
SA السعودية|سعودي
PK باكستان|باكستاني|باكستانية
IN الهند|هندي|هندية
TR تركيا|تركي|تركية
GB بريطانيا|بريطاني|بريطانية|المملكة المتحدة
IQ العراق|عراقي|عراقية
OM عمان|سلطنة عمان|عماني|عمانية
SD السودان|سوداني|سودانية
DZ الجزائر|جزائري|جزائرية
MA المغرب|مغربي|مغربية
TN تونس|تونسي|تونسية
PS فلسطين|فلسطيني|فلسطينية
ML مالي
MR موريتانيا|موريتاني|موريتانية
BD بنغلاديش|بنغالديش|بنغلاديشي
US أمريكا|امريكا|أمريكي|امريكي|الولايات المتحدة
FR فرنسا|فرنسي|فرنسية
DE ألمانيا|المانيا|ألماني|الماني
RU روسيا|روسي|روسية
KE كينيا|كيني
ET إثيوبيا|اثيوبيا|إثيوبي|اثيوبي
ER إريتريا|اريتريا|إريتري|اريتري
TD تشاد|تشادي
NE النيجر
CN الصين|صيني
PH الفلبين|فلبيني
ID إندونيسيا|اندونيسيا|إندونيسي
MY ماليزيا|ماليزي"""


def _ar_norm(s):
    s = unicodedata.normalize("NFKC", s or "")
    s = "".join(c for c in s if "\u0621" <= c <= "\u064a")
    return s.translate(str.maketrans("أإآٱى", "اااای"))


def _ar_key(s):
    return "".join(sorted(_ar_norm(s)))


# Exact words first; letters in any order only when no two countries share
# them (Syria and Russia do: "سوريا", "روسيا").
AR_EXACT, AR, _AMBIGUOUS = {}, {}, set()
for _line in _AR.strip().splitlines():
    _code, _names = _line.split(" ", 1)
    for _n in _names.split("|"):
        AR_EXACT[_ar_norm(_n)] = _code
        _k = _ar_key(_n)
        if AR.get(_k, _code) != _code:
            _AMBIGUOUS.add(_k)
        AR.setdefault(_k, _code)
for _k in _AMBIGUOUS:
    del AR[_k]


def arabic_code(cell):
    """ISO alpha-2 code for a UAE nationality cell, or "" when unknown."""
    n = _ar_norm(cell)
    if len(n) < 3:
        return ""
    return AR_EXACT.get(n) or AR.get(_ar_key(cell), "")
