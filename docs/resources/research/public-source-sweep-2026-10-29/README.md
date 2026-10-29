# Public-source research sweep — 29 October 2026

Completed a bounded discovery pass: **48 queries**, including one Google browser query and 47 web-search queries, with **49 curated source records**. This is not an exhaustive scrape of Google or every forum. The catalog includes existing references, new access routes, candidate sources and rejected authority claims; it does not mean 49 new verified technical publications.

- [Source catalog](CATALOG.md): readable list with review depth and limits.
- [Machine-readable sources](sources.json): topic, provenance, existing-reference matches and page locators.
- [Search log](SEARCH-LOG.json): exact queries and access limitations.
- [Follow-up queue](FOLLOWUPS.md): specific unresolved questions.

The existing [176-source catalog](../../../RESOURCES.md) remains the main bibliography. Twelve records here explicitly map to existing entries, including two records for R101. Unmatched records have not been proven unique across every local note. No runtime code or installed mod files were changed.

## Findings worth pursuing

**The best immediate improvement is access to R101's full text.** A [Secret Projects discussion](https://www.secretprojects.co.uk/threads/f-22-avionics.39170/) exposed the filename of John A. Malas's 1997 paper, and a [readable nine-page mirror](https://www.mycity-military.com/uploads2/154453_575645487_IEEE%20MALAS%20F-22%20RADAR%20DEVELOPMENT.pdf) was located. Relevant passages on printed pages 832–834 describe a common avionics track file, sensor-manager tasking and decoupled radar measurement functions. The paper names Velocity Range Search; this does not establish a modern pilot-selectable VSR page. SAR is described as growth capability in this 1997 account. Architecture evidence must retain its date. The [publisher record](https://ieeexplore.ieee.org/document/622737/) identifies DOI 10.1109/NAECON.1997.622737; derivative references using 622690 should not overwrite it.

**There is a traceable EW article behind a much-repeated forum account.** The [F-16.net fusion thread](https://www.f-16.net/forum/viewtopic.php?t=9268) attributes its excerpt to Bill Sweetman's July 2000 Journal of Electronic Defense article, “FIGHTER EW.” The original issue was not obtained. This gives us a concrete library/publisher lookup instead of an anonymous claim. Repeated figures for detection range or beam width remain unverified.

**An obscure NASA volume contains relevant first-hand history.** James Blackwell's “Influence on Today's Aircraft” appears in [NASA-CP-3256 Volume 1](https://ntrs.nasa.gov/citations/19960047101), a 1996 publication of a 1992 symposium. Printed page 104 describes prototype sensor integration and flight demonstration on the 757 test bed. This is useful historical evidence hidden under a conference title about F-8 research; it is not an operational F-22 manual.

**Datalink and IFF require a configuration timeline.** [2016 ANG requirements](https://www.ang.af.mil/Portals/77/documents/ang_priorities_books/AFD-160404-028.pdf), [2017 program reporting](https://www.saffm.hq.af.mil/Portals/84/documents/financial_statements/FY%202017%20Air%20Force%20Agency%20Financial%20Report.pdf?ver=2017-11-15-165307-390), and [FY2023 procurement language](https://www.saffm.hq.af.mil/Portals/84/documents/FY23/PROCUREMENT_/FY23%20Air%20Force%20Aircraft%20Procurement%20Vol%20I.pdf?ver=G7mDgA6gGUT-vbPL4Xs1jA%3D%3D) provide dated evidence for receive-only baselines, transmit requirements and Mode 5 challenge/reply scope. These indexed passages do not establish a universal fleet delivery date. The [JEFX gateway demonstration](https://www.hanscom.af.mil/News/Article-Display/Article/381466/jefx-team-demonstrates-seamless-data-sharing/) must be distinguished from native onboard Link 16 transmit. IFDL and Link 16 are different real links; removing a redundant custom mod packet format does not erase that distinction.

**Current upgrade announcements cannot establish current fleet equipment.** [Lockheed Martin's January 2025 IRDS announcement](https://news.lockheedmartin.com/2025-01-22-Lockheed-Martin-to-Modernize-Air-Force-F-22-Raptor-with-Advanced-Infrared-Threat-Detection-Sensors) is an integration contract. The indexed F-22 SeE assessment in [GAO-26-108457, p. 86](https://www.gao.gov/assets/gao-26-108457.pdf) describes test delays and a forecast June 2029 hardware-requirement completion. IRDS and SeE must be tracked separately. [GAO-27-107676](https://files.gao.gov/reports/GAO-27-107676/index.html), published October 7, 2026, reports an estimated mid-2028 production decision for the F-22 EGI-M variant. Delivery, initial fielding and IOC are different milestones; none justifies assuming the modernization is already on every aircraft.

## Questions this pass did not settle

- Authentic current cockpit menus, detailed APG-77/ALR-94 performance and exact flight-control schedules were not recovered.
- [2015 GCAS reporting](https://www.airandspaceforces.com/article/fifth-gen-flight-test/) describes a selected-altitude system. This needs primary-source reconciliation before calling a terrain-based simulation implementation authentic.
- Historical SDB articles differ in how they discuss carried bombs versus independently assigned targets. No verified target-count restriction was established for the mod's selected software baseline.
- Real-aircraft publications cannot resolve DCS's private C++ ABI, native packet classification values or service lifecycle. Those require separate host evidence and live simulator qualification.

## Review and access rules

“Indexed” means a search result exposed relevant text; it does not mean the complete document was read. “Selected text read” means the named passages were accessed, not that every page or figure was reviewed. Null existing-reference fields mean no explicit match recorded, not proof of novelty.

Secret Projects direct access returned a challenge/403; Key Publishing was blocked by robots rules. NASA's large PDF was successfully read in memory after the web tool's size limit. GAO's annual-assessment PDF remained blocked for full retrieval; FY2026 procurement Volume II failed through both attempted retrieval paths. These limits are recorded rather than concealed.

Forum posts, mod feature lists, game manuals, anonymous study cards and range calculators are useful leads or comparison artifacts. They do not authenticate real-aircraft parameters. Search-engine “published” or “crawled” ages can be wrong; document dates and configuration labels take precedence. No inference about the Discord poster's access or credibility follows from this research.
