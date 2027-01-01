import Foundation
import Testing
@testable import ThresholdKit

/// Places near a border, one or more per line: "code latitude longitude name".
private let places = """
CH 46.2370 6.1090 Geneva airport terminal
FR 46.2450 6.0960 Geneva airport, French side by Ferney
FR 46.2575 6.1080 Ferney-Voltaire
CH 46.2044 6.1432 Genève
FR 46.1930 6.2350 Annemasse
CH 46.1925 6.2050 Thônex
FR 46.1420 6.0810 Saint-Julien-en-Genevois
CH 46.1700 6.1400 Carouge, south
FR 46.3710 6.4800 Thonon-les-Bains
CH 46.5197 6.6323 Lausanne
FR 46.4010 6.5900 Évian-les-Bains
FR 46.3330 6.0570 Divonne-les-Bains, south
CH 46.3830 6.2390 Nyon
CH 47.5596 7.5886 Basel
CH 47.5672 7.6070 Basel, Badischer Bahnhof quarter
DE 47.6150 7.6640 Lörrach
DE 47.5950 7.6200 Weil am Rhein
FR 47.5880 7.5600 Saint-Louis
FR 47.5900 7.5290 EuroAirport Basel-Mulhouse
DE 47.6970 8.6890 Büsingen
CH 47.6960 8.6350 Schaffhausen
DE 47.6633 9.1750 Konstanz, old town
CH 47.6480 9.1750 Kreuzlingen
CH 46.0037 8.9511 Lugano
IT 45.9700 8.9710 Campione d'Italia
CH 45.8320 9.0310 Chiasso
IT 45.8080 9.0850 Como
CH 46.1650 8.7990 Locarno
IT 46.1160 8.2900 Domodossola
CH 47.3769 8.5417 Zürich
CH 46.4908 9.8355 St. Moritz
IT 46.5380 10.1350 Livigno
LI 47.1410 9.5209 Vaduz
CH 47.1670 9.4780 Buchs
AT 47.2380 9.5980 Feldkirch
AT 47.5031 9.7471 Bregenz
DE 47.5460 9.6840 Lindau
FR 48.5734 7.7521 Strasbourg
DE 48.5730 7.8150 Kehl
DE 49.2402 6.9969 Saarbrücken
FR 49.1890 6.9000 Forbach
LU 49.6116 6.1319 Luxembourg
LU 49.4950 5.9800 Esch-sur-Alzette
FR 49.4700 5.9300 Villerupt
BE 49.6830 5.8160 Arlon
NL 50.8514 5.6910 Maastricht
DE 50.7753 6.0839 Aachen
NL 50.7700 6.0100 Vaals
BE 50.6326 5.5797 Liège
FR 50.6292 3.0573 Lille
BE 50.7450 3.2100 Mouscron
NL 51.4416 5.4697 Eindhoven
BE 51.4425 4.9310 Baarle-Hertog
FR 43.7750 7.4970 Menton
IT 43.7910 7.6080 Ventimiglia
MC 43.7384 7.4246 Monaco
MC 43.7405 7.4290 Monte-Carlo
MC 43.7300 7.4170 Fontvieille
FR 43.7420 7.4050 La Turbie road above Monaco
FR 43.7510 7.4410 Roquebrune
FR 43.6584 7.2159 Nice airport
IT 45.6495 13.7768 Trieste
SI 45.5480 13.7300 Koper
HR 45.4350 13.5230 Umag
SI 45.9550 13.6480 Nova Gorica
IT 45.9410 13.6210 Gorizia
VA 41.9022 12.4539 Saint Peter's
IT 41.9028 12.4964 Roma
SM 43.9360 12.4470 San Marino
IT 44.0594 12.5683 Rimini
AD 42.5063 1.5218 Andorra la Vella
FR 42.5900 1.8050 near Pas de la Case, L'Hospitalet
ES 42.3580 1.4590 La Seu d'Urgell
ES 42.4640 1.9800 Llívia
FR 42.4336 1.9436 Bourg-Madame
FR 43.3590 -1.7740 Hendaye
ES 43.3380 -1.7890 Irun
ES 43.3183 -1.9812 San Sebastián
GI 36.1408 -5.3536 Gibraltar
ES 36.1680 -5.3480 La Línea
ES 35.8890 -5.3160 Ceuta
MA 35.7595 -5.8340 Tanger
ES 35.2920 -2.9380 Melilla
MA 35.1740 -2.9290 Nador
PT 42.0270 -8.6450 Valença
ES 42.0480 -8.6440 Tui
PT 38.7223 -9.1393 Lisboa
PT 37.7412 -25.6756 Ponta Delgada
PT 32.6669 -16.9241 Funchal
ES 28.1235 -15.4363 Las Palmas
GB 51.5074 -0.1278 London
GB 55.0000 -7.3200 Derry
IE 54.9500 -7.7300 Letterkenny
IE 54.0000 -6.4000 Dundalk
GB 54.1750 -6.3400 Newry
IM 54.1520 -4.4860 Douglas
JE 49.1850 -2.1100 Saint Helier
GG 49.4550 -2.5360 Saint Peter Port
GG 49.7130 -2.2050 Alderney
DK 55.6761 12.5683 København
SE 55.6050 13.0038 Malmö
DK 56.0360 12.6130 Helsingør
SE 56.0465 12.6945 Helsingborg
DE 54.7937 9.4469 Flensburg
DK 54.9130 9.7920 Sønderborg
SE 65.8350 24.1370 Haparanda
FI 65.8480 24.1600 Tornio
AX 60.0970 19.9350 Mariehamn
NO 59.9139 10.7522 Oslo
NO 69.6492 18.9553 Tromsø
SJ 78.2232 15.6267 Longyearbyen
FO 62.0107 -6.7741 Tórshavn
IS 64.1466 -21.9426 Reykjavík
GL 64.1814 -51.6941 Nuuk
EE 59.3800 28.1950 Narva
RU 59.3750 28.2150 Ivangorod
RU 54.7104 20.4522 Kaliningrad
PL 52.3470 14.5600 Słubice
DE 52.3470 14.5410 Frankfurt (Oder)
DE 51.1500 14.9800 Görlitz
PL 51.1500 15.0100 Zgorzelec
CZ 49.7500 18.6200 Český Těšín
PL 49.7500 18.6420 Cieszyn
SK 48.1486 17.1077 Bratislava
AT 48.1420 16.9500 Hainburg side
HU 47.4979 19.0402 Budapest
SK 47.7630 18.1300 Komárno
HU 47.7400 18.1200 Komárom
RO 43.9037 25.9699 Giurgiu
BG 43.8356 25.9657 Ruse
RS 44.7866 20.4489 Beograd
XK 42.6629 21.1655 Prishtina
MK 41.9981 21.4254 Skopje
ME 42.4304 19.2594 Podgorica
BA 42.7110 18.3430 Trebinje
HR 42.6507 18.0944 Dubrovnik
AL 41.3275 19.8187 Tirana
GR 39.6243 19.9217 Kerkyra
GR 36.4350 28.2170 Rodos
TR 36.8550 28.2740 Marmaris
TR 41.0082 28.9784 İstanbul
CY 35.1660 33.3650 Nicosia, south
CY 35.1900 33.3600 Nicosia, north
CY 34.5900 32.9880 Akrotiri
MT 35.8989 14.5146 Valletta
UA 50.4501 30.5234 Kyiv
IL 32.0853 34.7818 Tel Aviv
PS 31.9038 35.2034 Ramallah
PS 31.5017 34.4668 Gaza
IL 29.5577 34.9519 Eilat
JO 29.5320 35.0060 Aqaba
EG 29.4900 34.9000 Taba
LB 33.8938 35.5018 Beirut
SY 33.5138 36.2765 Damascus
SA 26.2172 50.1971 Khobar
BH 26.2285 50.5860 Manama
AE 25.2048 55.2708 Dubai
OM 26.1800 56.2400 Khasab
QA 25.2854 51.5310 Doha
EH 27.1253 -13.1625 Laayoune
SO 9.5600 44.0650 Hargeisa
DJ 11.5721 43.1456 Djibouti
CD -4.4419 15.2663 Kinshasa
CG -4.2634 15.2429 Brazzaville
ZM -17.8500 25.8540 Livingstone
ZW -17.9310 25.8300 Victoria Falls
LS -29.3151 27.4869 Maseru
SZ -26.3054 31.1367 Mbabane
RE -20.8789 55.4481 Saint-Denis
MU -20.1609 57.5012 Port Louis
YT -12.7806 45.2278 Mamoudzou
SH -15.9250 -5.7180 Jamestown
SG 1.3521 103.8198 Singapore
SG 1.4430 103.7860 Woodlands
MY 1.4620 103.7640 Johor Bahru
ID 1.1300 104.0530 Batam
BN 4.9031 114.9398 Bandar Seri Begawan
TL -8.5569 125.5603 Dili
ID -10.1772 123.6070 Kupang
HK 22.3193 114.1694 Hong Kong
HK 22.3080 113.9185 Hong Kong airport
HK 22.5290 114.1130 Lok Ma Chau side
CN 22.5431 114.0579 Shenzhen
MO 22.1987 113.5439 Macau
MO 22.1470 113.5620 Cotai
CN 22.2710 113.5767 Zhuhai
CN 22.1280 113.5300 Hengqin
TW 25.0330 121.5654 Taipei
TW 24.4493 118.3767 Kinmen
CN 24.4798 118.0894 Xiamen
KR 37.5665 126.9780 Seoul
KP 39.0392 125.7625 Pyongyang
JP 26.2124 127.6809 Naha
MV 4.1755 73.5093 Malé
LK 6.9271 79.8612 Colombo
IN 31.6340 74.8723 Amritsar
PK 31.5204 74.3587 Lahore
NP 27.7172 85.3240 Kathmandu
TH 17.8783 102.7420 Nong Khai
LA 17.9757 102.6331 Vientiane
US 42.3314 -83.0458 Detroit
CA 42.3000 -83.0250 Windsor
US 43.0962 -79.0377 Niagara Falls, New York
CA 43.0896 -79.0849 Niagara Falls, Ontario
US 48.9930 -122.7480 Blaine
CA 49.1000 -122.7500 Surrey
US 32.7157 -117.1611 San Diego
MX 32.5149 -117.0382 Tijuana
US 31.7619 -106.4850 El Paso
MX 31.7200 -106.4600 Ciudad Juárez
US 21.3069 -157.8583 Honolulu
US 51.8800 -176.6580 Adak
PR 18.4655 -66.1057 San Juan
VI 18.3419 -64.9307 Charlotte Amalie
VG 18.4286 -64.6185 Road Town
MF 18.0700 -63.0850 Marigot
SX 18.0260 -63.0450 Philipsburg
BL 17.8960 -62.8500 Gustavia
GP 16.2411 -61.5331 Pointe-à-Pitre
MQ 14.6161 -61.0588 Fort-de-France
GF 4.9224 -52.3135 Cayenne
SR 5.4978 -54.0553 Albina
AW 12.5186 -70.0358 Oranjestad
CW 12.1091 -68.9317 Willemstad
BQ 12.1500 -68.2700 Kralendijk
BM 32.2949 -64.7814 Hamilton
KY 19.2866 -81.3744 George Town
CU 19.9200 -75.1500 Guantánamo base
DO 18.4861 -69.9312 Santo Domingo
HT 18.5944 -72.3074 Port-au-Prince
AR -25.5970 -54.5780 Puerto Iguazú
BR -25.5163 -54.5854 Foz do Iguaçu
PY -25.5097 -54.6111 Ciudad del Este
FK -51.6977 -57.8517 Stanley
PF -17.5516 -149.5585 Papeete
NC -22.2711 166.4416 Nouméa
FJ -16.8000 -179.9800 Taveuni, past 180 degrees
RU 66.1600 -169.8000 Chukotka, past 180 degrees
WS -13.8333 -171.7667 Apia
KI 1.8700 -157.4000 Kiritimati
AQ -90.0000 0.0000 South Pole
AQ -77.8460 166.6760 McMurdo
XZ 90.0000 0.0000 North Pole
XZ 45.0000 -35.0000 North Atlantic
XZ 0.0000 -140.0000 Pacific
XZ 43.0000 7.6000 between Nice and Corsica
XZ -30.0000 180.0000 on the 180th meridian
FR 43.6000 7.2500 8 km off Nice
ES 41.3000 2.3500 off Barcelona
CH 46.4700 6.5200 Lake Geneva, north half
FR 46.4150 6.5600 Lake Geneva, south half
"""

private func line(_ text: Substring) -> (CountryCode, Coordinate, String) {
    let parts = text.split(separator: " ", maxSplits: 3)
    return (CountryCode(String(parts[0])), Coordinate(latitude: Double(parts[1])!, longitude: Double(parts[2])!), String(parts[3]))
}

private func at(_ latitude: Double, _ longitude: Double) -> Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

@Suite struct GeoTests {
    let index = CountryIndex.shared

    @Test func knownPlaces() {
        for (country, coordinate, name) in places.split(separator: "\n").map(line) {
            let match = index.match(coordinate)
            #expect(match.country == country, "\(name): \(match.country.rawValue), \(Int(min(match.borderDistance, 1e9))) m")
        }
    }

    @Test func distanceToTheBorder() {
        // The middle of the Rhine bridge between Strasbourg and Kehl is some 1,700 m from this square.
        #expect((500...6_000).contains(index.match(at(48.5734, 7.7521)).borderDistance))
        // Bern is some 45 km from France; Paris and Honolulu are far from everything.
        #expect((30_000...50_000).contains(index.match(at(46.9480, 7.4474)).borderDistance))
        #expect(index.match(at(48.8566, 2.3522)).borderDistance == .infinity)
        #expect(index.match(at(21.3069, -157.8583)).borderDistance == .infinity)
        // Across the water: Helsingør sees Sweden at some 4 km.
        #expect((3_000...6_000).contains(index.match(at(56.0360, 12.6130)).borderDistance))
        let terminal = index.match(at(46.2370, 6.1090))
        #expect(terminal.isCertain(accuracy: 50))
        #expect(!terminal.isCertain(accuracy: 5_000))
    }

    @Test func coastRule() {
        // The beaches of the Landes: one side is the open ocean.
        #expect(index.match(at(44.5, -1.50)).country.rawValue == "FR")
        #expect(index.match(at(44.5, -2.5)).country == .internationalWaters)
        let coast = index.match(at(44.5, -1.66)) // some 30 km from the beach
        #expect(coast.country == (coast.borderDistance > CountryIndex.coastLimit ? .internationalWaters : CountryCode("FR")))
        // Both sides of the 180th meridian see the same island.
        #expect(index.match(at(-16.9, 180)).country.rawValue == "FJ")
        #expect(index.match(at(-16.9, -180)).country.rawValue == "FJ")
        #expect(index.match(at(-16.9, 180.2)).country == index.match(at(-16.9, -179.8)).country)
    }

    @Test func strangeInput() {
        #expect(index.match(at(.nan, 0)).country == .internationalWaters)
        #expect(index.match(at(0, .infinity)).country == .internationalWaters)
        for latitude in stride(from: -90.0, through: 90, by: 7.5) {
            for longitude in stride(from: -180.0, through: 180, by: 7.5) {
                let match = index.match(at(latitude, longitude))
                #expect(match.borderDistance >= 0)
                _ = index.timeZone(at: at(latitude, longitude), in: match.country)
            }
        }
    }

    @Test func codes() {
        let codes = index.countries.map(\.rawValue)
        #expect(codes == codes.sorted())
        #expect(codes.count == Set(codes).count)
        #expect(codes.allSatisfy { $0.count == 2 && $0 != "XZ" })
        // The 249 codes of ISO 3166-1 and Kosovo.
        #expect(codes.count == 250)
        let iso = Set(Locale.Region.isoRegions.map(\.identifier))
        #expect(codes.filter { !iso.contains($0) && $0 != "XK" }.isEmpty)
    }

    @Test func shapes() {
        for detail in CountryIndex.Detail.allCases {
            let shapes = index.shapes(detail)
            #expect(shapes.map(\.country) == index.countries)
            #expect(shapes.allSatisfy { !$0.polygons.isEmpty && $0.polygons.allSatisfy { $0.allSatisfy { $0.count > 2 } } })
            #expect(index.borders(detail).allSatisfy { $0.count > 1 })
        }
        // Lesotho is a hole in South Africa.
        let hole = index.shapes.first { $0.country.rawValue == "ZA" }?.polygons.contains { $0.count > 1 }
        #expect(hole == true)
    }

    @Test func timeZones() {
        func zone(_ latitude: Double, _ longitude: Double) -> String {
            index.timeZone(at: at(latitude, longitude), in: index.match(at(latitude, longitude)).country).identifier
        }
        #expect(zone(38.7223, -9.1393) == "Europe/Lisbon")
        #expect(zone(37.7412, -25.6756) == "Atlantic/Azores")
        #expect(zone(40.7128, -74.0060) == "America/New_York")
        #expect(zone(33.4484, -112.0740) == "America/Phoenix")
        #expect(zone(32.7767, -96.7970) == "America/Chicago")
        #expect(zone(25.7617, -80.1918) == "America/New_York")
        #expect(zone(27.7172, 85.3240) == "Asia/Kathmandu")
        #expect(["Asia/Shanghai", "Asia/Urumqi"].contains(zone(43.8256, 87.6168)))
        #expect(zone(31.2304, 121.4737) == "Asia/Shanghai")
        #expect(zone(47.3769, 8.5417) == "Europe/Zurich")
        #expect(zone(43.2965, 5.3698) == "Europe/Paris")
        #expect(zone(28.1235, -15.4363) == "Atlantic/Canary")
        #expect(zone(-20.8789, 55.4481) == "Indian/Reunion")
        #expect(zone(-31.9523, 115.8613) == "Australia/Perth")
        #expect(zone(-34.9285, 138.6007) == "Australia/Adelaide")
        #expect(zone(42.6629, 21.1655) == "Europe/Belgrade")
        #expect(index.timeZone(at: at(0, -140), in: .internationalWaters).secondsFromGMT() == -9 * 3_600)
        #expect(index.timeZone(at: at(0, 179), in: .internationalWaters).secondsFromGMT() == 12 * 3_600)
    }

    @Test func sightingAtMidnight() {
        // 23:50 on New Year's Eve in New York is already the next year in London.
        let sighting = Sighting(instant: Date(timeIntervalSince1970: 1_767_243_000), coordinate: at(40.7580, -73.9855), source: .photo)
        #expect(sighting.country.rawValue == "US")
        #expect(sighting.day == Day(2025, 12, 31))
    }

    /// The limits are for a release build on a phone; a debug build has ten times more.
    @Test func speed() {
        let clock = ContinuousClock(), loading = clock.measure { _ = CountryIndex() }
        #expect(loading < .milliseconds(1_500))
        let fixes = places.split(separator: "\n").map { line($0).1 }
        let lookups = clock.measure { for fix in fixes { _ = index.match(fix) } }
        #expect(lookups / fixes.count < .milliseconds(2))
        print("load", loading, "lookup", lookups / fixes.count)
    }
}
