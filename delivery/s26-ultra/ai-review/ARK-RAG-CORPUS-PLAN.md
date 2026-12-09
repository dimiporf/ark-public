# ARK offline knowledge corpus plan

**Status:** initial implementation and evaluation in progress.
**Reviewed:** 2026-12-09.
**Scope:** inspect the bundled knowledge assets, then identify high-value additions for First Aid, Water, Shelter, Food, and Comms/Navigation using authoritative public guidance. These are candidate topics and sources, not ready-to-ship medical or operational instructions.

## Current coverage observed

- The bundled `assets/modules/first_aid.en.json` is an English/Greek retrieval pack with source URLs and provenance metadata, covering scene safety, severe bleeding, adult/child and infant choking, burns, anaphylaxis, poisoning, snakebite, heat stroke, hypothermia, stroke, seizure, and possible fracture/ankle injury.
- `assets/modules/emergency_core.en.json` adds source-backed Water/Sanitation, Shelter/Weather/CO, Food, Communications/Navigation, and civilian unexploded-ordnance awareness passages. These are concise atomic retrieval passages, not scripted dialogues. Coverage remains a first slice and requires broader source review before emergency-grade claims.
- The corpus is deliberately quality-first and currently tens of kilobytes, not 1 GB. Retrieval tests are not model-answer validation; see `ARK-RAG-RANDOM-EVAL.md` and the newer guarded device evaluation when available.
- First Aid additions should preserve the existing pack’s fail-closed scope and current certified-guidance caveats. Avoid turning this proposal into a diagnosis or a substitute for dispatch.

## Recommended topic additions

### First Aid — highest priority gaps

1. **CPR/AED and cardiac arrest recognition:** unresponsive and not breathing normally; call local emergency services, get AED, dispatcher instructions, and explicit limits around trained/rescuer comfort. Separate adult, child, infant procedures and verify technique against current local training authority before publishing.
2. **Shock and severe injury:** signs of shock after bleeding/injury, keeping the person warm, monitoring breathing/responsiveness, safe positioning and transport/rescue escalation.
3. **Fracture, sprain, and remote evacuation:** assess scene and circulation/sensation; avoid unnecessary movement or improvised reduction; when to call rescue and how to communicate location.
4. **Drowning/electrical injury/chest pain:** rescuer scene safety first, emergency activation, CPR/AED only when safe and within training; make high-risk branching explicit.
5. **Heat illness beyond heat stroke and cold injury beyond hypothermia:** distinguish less severe warning signs from emergency red flags without delaying cooling or rescue.

### Water and sanitation — create a new pack

1. **Find and prioritize safe water:** official emergency sources, storage, household sources that are safe vs never potable (e.g. radiators/boilers), local advisories.
2. **Treatment decision tree:** boiling, filtration plus disinfection, and limits: boiling/disinfection does not remove fuel/toxic chemicals/radioactive contamination; defer to local health authority notices.
3. **Floodwater and well contamination:** do not drink/bathe/use for food preparation where contaminated; private-well inspection/disinfection and testing require local authority guidance.
4. **Emergency hygiene and sanitation:** safe handwashing, wound contact with floodwater, human waste separation/disposal, diarrhea prevention, and limits of sanitizer when hands are dirty or chemically contaminated.
5. **Water quantity and vulnerable needs:** distinguish planning estimates from individual medical needs; include infants, pregnancy, heat, illness, and pets as prompts to seek official/local advice rather than unsupported universal quantities.

### Shelter and weather — create a new pack

1. **Evacuation vs shelter-in-place:** follow official alerts/orders; identify a sturdy shelter, route, and local shelter source; do not use generic advice to stay when local evacuation is ordered.
2. **Flash flood / rising water:** get to higher ground early; avoid ravines, drainage channels, floodwater, and crossing flooded roads/streams. Include the danger of low-ground shelter as a separate high-risk rule.
3. **Thunderstorm/lightning:** tent, picnic shelter, porch, and small shed are not safe lightning shelters; go to substantial building or hard-topped vehicle; wait 30 minutes after last thunder before resuming activity.
4. **Wind, falling trees, heat/cold exposure:** avoid dead/damaged trees and overhead limbs, exposed ridges, and flood paths; wet/cold hypothermia recognition and safe insulation/ventilation.
5. **Carbon monoxide and fire:** outdoor-only generators/camping stoves/grills; generator distance from openings per current local authority guidance; CO alarm; no improvised indoor combustion heat. Provide explicit fire-ban and extinguishing rules linked to jurisdiction.

### Food — create a new pack

1. **Power outage temperature/time rules:** refrigerator/freezer windows, thermometer checks, discard rules; never taste-test uncertain food.
2. **Flood/fire/chemical exposure:** discard food touching floodwater; damaged cans/packaging; when contamination cannot be made safe by cooking.
3. **Low-resource meals and water-aware planning:** no-cook shelf-stable options, special diets/infant formula/pets, safe water and sanitation needs.
4. **Safe cooking in outages:** outdoor appliance use only as designed; prohibit camp stoves/grills/generators indoors or in tents/partial enclosures because of CO; fire rules.
5. **Food storage and spoilage:** protect from floodwater/pests, hand hygiene, safe thawing and cooking temperatures from USDA/FoodSafety.gov.

### Comms and Navigation — create a new pack

1. **Emergency contact plan:** local emergency numbers, out-of-area contact, meeting points, text-first fallback when networks are congested, printed contacts and accessibility needs.
2. **Calling for rescue:** concise location report: coordinates if available, route/trailhead, last known location, visible landmarks, party count, injuries/medical needs, clothing/equipment, weather, callback plan.
3. **Lost-person protocol:** stop, assess, use map/compass/GPS/landmarks, retrace only if safe; if unable to safely self-rescue, contact rescue and stay put unless there is immediate danger.
4. **Device/radio failure:** conserve battery, keep phone dry/warm, avoid claiming a device can send SOS without confirming compatible service/subscription/coverage; use local emergency beacons/radios according to official instructions.
5. **Navigation under hazards:** avoid crossing floodwater, unsafe terrain, lightning-exposed ridges, and closed routes; prioritize official alerts and evacuation routes over app routing.

## Source set for candidate passages

Prefer primary government and established first-aid authorities. Keep each passage narrow, dated, attributable, and jurisdiction-scoped. Recheck sources before every corpus release.

### First Aid

- [American Red Cross — First Aid Steps](https://www.redcross.org/take-a-class/first-aid/performing-first-aid/first-aid-steps) — scene safety and escalation.
- [American Red Cross — Life-Threatening External Bleeding](https://www.redcross.org/take-a-class/resources/learn-first-aid/bleeding-life-threatening-external) — severe bleeding, pressure, tourniquet/packing caveats.
- [American Heart Association — Adult Basic Life Support](https://cpr.heart.org/en/resuscitation-science/cpr-and-ecc-guidelines/adult-basic-life-support/) — choking and adult BLS; check current algorithms and local training scope.
- [CDC — Recognizing Hypothermia](https://www.cdc.gov/natural-disasters/psa-toolkit/recognizing-hypothermia.html) — symptoms and immediate medical escalation.
- [CDC/NIOSH — Heat-related Illnesses](https://www.cdc.gov/niosh/heat-stress/about/illnesses.html) — heat illness red flags and rapid cooling.
- [CDC/NIOSH — Venomous Snakes](https://www.cdc.gov/niosh/outdoor-workers/about/venomous-snakes.html) — snakebite first aid and actions to avoid.
- [Poison Control — Immediate Assistance](https://www.poison.org/need-immediate-assistance) — ingestion/exposure response; route users to local poison services outside the U.S.

### Water and sanitation

- [CDC — How to Make Water Safe in an Emergency](https://www.cdc.gov/water-emergency/about/) — boil/filter/disinfect decision and chemical contamination limitations.
- [CDC — Find Clean Water in an Emergency](https://www.cdc.gov/water-emergency/about/how-to-find-clean-water-in-an-emergency.html) — alternative sources and contamination warnings.
- [CDC — Personal Hygiene During an Emergency](https://www.cdc.gov/water-emergency/safety/guidelines-for-personal-hygiene-during-an-emergency.html) — handwashing, wounds, floodwater and hygiene.
- [CDC — Disinfect Wells After an Emergency](https://www.cdc.gov/water-emergency/about/how-to-disinfect-wells-after-an-emergency.html) — local authority coordination, treatment and testing.

### Shelter and weather

- [FEMA/Ready.gov — Hurricane preparedness](https://www.ready.gov/hurricanes) — evacuation, higher ground, shelter, and CO rules; follow local orders.
- [National Weather Service — Lightning safety outdoors](https://www.weather.gov/safety/lightning-outdoors) — shelter limits and exposure reduction.
- [National Park Service — Finding and setting up a campsite](https://home.nps.gov/subjects/camping/finding-and-setting-up-a-campsite.htm) — flash flood, wind, lightning, dead-branch and ravine hazards.
- [CDC — Protect Yourself During a Power Outage](https://www.cdc.gov/natural-disasters/response/what-to-do-protect-yourself-during-a-power-outage.html) — generator distance, CO, and indoor camping-stove prohibition.

### Food

- [FoodSafety.gov — Food safety in a disaster or emergency](https://www.foodsafety.gov/keep-food-safe/food-safety-in-disaster-or-emergency) — outage, flood and emergency food supply.
- [FoodSafety.gov — Food safety during a power outage](https://www.foodsafety.gov/food-safety-charts/food-safety-during-power-outage) — time/temperature discard chart.
- [USDA Food Safety and Inspection Service — Safe minimum internal temperatures](https://www.fsis.usda.gov/food-safety/safe-food-handling-and-preparation/food-safety-basics/safe-temperature-chart) — cooking temperature reference.

### Comms and Navigation

- [Ready.gov — Make a plan](https://www.ready.gov/plan) — household communication and meeting plans.
- [Ready.gov — Family emergency communication plan (PDF)](https://www.ready.gov/sites/default/files/2020-03/family-emergency-communication-planning-document.pdf) — contact lists, out-of-area contact, text practice.
- [National Park Service — Outdoor Emergency Plan](https://home.nps.gov/articles/gtgemergencyplan.htm) — lost-person procedure and what to report to rescuers.
- [National Park Service — Yosemite Wilderness Safety](https://www.nps.gov/yose/planyourvisit/wilderness_safety.htm) — map/compass, stay put if disoriented, rescue location details.

## Corpus quality and safety requirements

- Maintain separate, source-backed packs by topic with stable passage IDs, reviewed dates, jurisdiction, risk class, and retrieval terms (including tested Greek and English synonyms).
- Prefer short passages that answer one decision point. Include red flags, what to do now, what not to do, when to call local emergency services, and uncertainty/limitations.
- Do not encode U.S.-specific numbers as universal. Store jurisdiction, local-number behavior, and translation separately.
- Tag every high-risk passage for human review; verify claims against current first-party sources and avoid unsupported procedures. Require a second reviewer for medical, water disinfection, fire/CO, and evacuation content.
- Add retrieval tests for ambiguous terms, misspellings, Greek inflections, follow-up context, false-positive matching, and fail-closed behavior. A retrieved citation alone is not proof the answer used it correctly.
- Make freshness visible to maintainers: source URL, access/review date, owner, next review date, and change log. Revalidate volatile guidance and local restrictions before release.
