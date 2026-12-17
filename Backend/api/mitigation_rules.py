"""Layered rule-based mitigation & personal protection recommendations.

Layer 1 (data_driven): Triggered only from verified available model outputs
and real input features, with explicit MitigationEvidence.
Layer 2 (contextual): Practical preventive urban-heat measures relevant even
when no data threshold is triggered; never fabricated as data-driven.
Layer 3 (personal_protection): General preventive health and sun-protection
guidance; not satellite LST predictions.
"""

from __future__ import annotations

from dataclasses import dataclass

from .schemas import HeatContextSummary, MitigationEvidence, MitigationRecommendation


@dataclass(frozen=True)
class RuleContext:
    point_id: int
    week_start: str
    latitude: float | None
    longitude: float | None
    model1_lst_c: float | None
    model1_status: str
    model2_anomaly_c: float | None
    model2_status: str
    features: dict[str, float | None]


def _f(features: dict[str, float | None], *names: str) -> tuple[str | None, float | None]:
    for name in names:
        if name in features and features[name] is not None:
            return name, float(features[name])
    return None, None


def _has(value: float | None) -> bool:
    return value is not None


def build_heat_context(ctx: RuleContext) -> HeatContextSummary:
    if ctx.model1_status == "available" and _has(ctx.model1_lst_c):
        lst = float(ctx.model1_lst_c)
        if lst >= 38.0:
            lst_cat = "high"
        elif lst >= 35.0:
            lst_cat = "elevated"
        else:
            lst_cat = "moderate"
    else:
        lst = None
        lst_cat = "unavailable"

    if ctx.model2_status == "available" and _has(ctx.model2_anomaly_c):
        anom = float(ctx.model2_anomaly_c)
        if anom >= 0.5:
            anom_cat = "warmer_than_city"
        elif anom <= -0.5:
            anom_cat = "cooler_than_city"
        else:
            anom_cat = "near_city_average"
    else:
        anom = None
        anom_cat = "unavailable"

    parts: list[str] = []
    if lst is not None:
        parts.append(f"Model 1 satellite LST estimate is {lst:.2f} °C ({lst_cat}).")
    else:
        parts.append("Model 1 satellite LST estimate is unavailable for this grid/week.")
    if anom is not None:
        sign = "+" if anom >= 0 else ""
        parts.append(f"Model 2 spatial anomaly is {sign}{anom:.2f} °C ({anom_cat.replace('_', ' ')}).")
    else:
        parts.append("Model 2 spatial anomaly is unavailable for this grid/week.")
    parts.append("Satellite LST is not air temperature or human heat index.")

    return HeatContextSummary(
        lst_category=lst_cat,
        anomaly_category=anom_cat,
        lst_c=lst,
        anomaly_c=anom,
        summary=" ".join(parts),
    )


def _contextual_recommendations() -> list[MitigationRecommendation]:
    return [
        MitigationRecommendation(
            id="ctx-pedestrian-canopies",
            category="Shade Canopies & Awnings",
            title="Install shade canopies along walkways and entrances",
            priority="medium",
            target="Pedestrian walkways, transit stops, and exposed building entrances",
            impact="Not quantified (preventive urban design option)",
            description="Adding awnings, pergolas, and walkway canopies reduces direct solar exposure for people walking or waiting outdoors. This is a general preventive option, not triggered by a canopy-measurement column.",
            badge="Contextual prevention",
            details="Prioritize south- and west-facing building entrances, transit waiting areas, and busy pedestrian links.",
            implementation_steps=[
                "Identify unshaded walkways, transit stops, and exposed building entrances.",
                "Install durable awnings, fabric sails, or louvered canopies suited to local wind and rain.",
                "Pair overhead shade with clear sightlines and safe pedestrian clearance.",
            ],
            reason="The active dataset does not measure existing canopy cover, so shade structures remain a practical preventive measure.",
            origin="contextual",
            planning_eligible=True,
            evidence=[],
            data_status="contextual",
        ),
        MitigationRecommendation(
            id="ctx-public-waiting-shade",
            category="Shade Canopies & Awnings",
            title="Provide shade at public, school, and activity areas",
            priority="medium",
            target="Public waiting areas, outdoor activity courts, and school/campus yards",
            impact="Not quantified (preventive urban design option)",
            description="Shaded seating and covered outdoor gathering areas reduce direct sun exposure during daytime use.",
            badge="Contextual prevention",
            details="Useful for schoolyards, campus plazas, parks, and community waiting zones where people spend time outdoors.",
            implementation_steps=[
                "Map daytime gathering spots such as school courtyards, benches, and queues.",
                "Add modular shade structures or tree-shaded seating where permanent roofs are impractical.",
                "Schedule maintenance checks for fabric tension and structural anchors.",
            ],
            reason="Preventive shade infrastructure supports safer outdoor spaces even when no specific grid threshold is triggered.",
            origin="contextual",
            planning_eligible=True,
            evidence=[],
            data_status="contextual",
        ),
        MitigationRecommendation(
            id="ctx-indoor-ventilation",
            category="Buildings & Rooftops",
            title="Improve indoor cross-ventilation and window shading",
            priority="medium",
            target="Homes, classrooms, and workplaces in the selected area",
            impact="Not quantified (preventive building option)",
            description="External window shading and natural cross-ventilation help limit indoor heat buildup when outdoor air is cooler or breezy.",
            badge="Contextual prevention",
            details="Use external blinds, shutters, or overhangs on sun-exposed windows and open opposite vents during cooler hours when air quality allows.",
            implementation_steps=[
                "Check which windows receive direct afternoon sun and add exterior blinds or overhangs.",
                "Enable cross-ventilation during cooler morning and evening hours where safe.",
                "Use ceiling or portable fans to support air movement indoors.",
            ],
            reason="Building-level ventilation and shading are practical preventive steps regardless of grid-level model thresholds.",
            origin="contextual",
            planning_eligible=True,
            evidence=[],
            data_status="contextual",
        ),
        MitigationRecommendation(
            id="ctx-permeable-pavement",
            category="Roads & Paved Surfaces",
            title="Use permeable paving and reduce impervious surfaces",
            priority="low",
            target="Parking lots, courtyards, and low-traffic paved zones",
            impact="Not quantified (preventive surface option)",
            description="Replacing unnecessary dark asphalt or concrete with permeable pavers or vegetated strips can reduce heat retention and runoff. Note: road-density and surface-material features are not verified in the active dataset.",
            badge="Contextual prevention",
            details="Best suited for sidewalks, driveways, and parking bays rather than heavy-freight lanes.",
            implementation_steps=[
                "Audit paved courtyards or parking areas that can be converted to permeable pavers or grass-grid.",
                "Select lighter-colored, permeable materials where drainage and load requirements allow.",
                "Combine permeable borders with drought-tolerant groundcover.",
            ],
            reason="Road and surface-material columns are not available in the active schema, so this is offered as general preventive guidance.",
            origin="contextual",
            planning_eligible=True,
            evidence=[],
            data_status="contextual",
        ),
        MitigationRecommendation(
            id="ctx-roadside-vegetation",
            category="Roads & Paved Surfaces",
            title="Add roadside vegetation and vegetated roofs where suitable",
            priority="low",
            target="Exposed street edges and structurally suitable flat roofs",
            impact="Not quantified (preventive greening option)",
            description="Street-edge planting strips and technically vetted vegetated roofs can complement urban shading. Roof greening should only be used where structural load, waterproofing, and maintenance are confirmed.",
            badge="Contextual prevention",
            details="Verify underground utilities along streets and structural engineering capacity before installing green roofs.",
            implementation_steps=[
                "Identify wide road verges or medians suitable for low-maintenance shrubs and trees.",
                "For rooftops, confirm structural load capacity and waterproofing before any vegetated roof installation.",
                "Use native, drought-tolerant plant species to minimize irrigation demand.",
            ],
            reason="Preventive street and building greening option; not directly triggered by a road-density feature.",
            origin="contextual",
            planning_eligible=True,
            evidence=[],
            data_status="contextual",
        ),
    ]


def _personal_protection_recommendations() -> list[MitigationRecommendation]:
    return [
        MitigationRecommendation(
            id="personal-hydration",
            category="Personal Heat Protection",
            title="Drink water regularly throughout the day",
            priority="medium",
            target="Daily personal routine",
            impact="General preventive health guidance (not a satellite prediction)",
            description="Stay hydrated before, during, and after time outdoors, even before feeling thirsty.",
            badge="Personal protection",
            details="Carry a reusable water bottle and take regular sips when walking or working outside.",
            implementation_steps=[
                "Carry water when commuting or spending time outdoors.",
                "Drink at regular intervals rather than waiting until thirsty.",
                "Prefer plain water or oral rehydration over sugary or caffeinated drinks in hot weather.",
            ],
            reason="General preventive health advice for warm urban conditions; not derived from satellite LST.",
            origin="personal_protection",
            planning_eligible=True,
            evidence=[],
            data_status="general_guidance",
        ),
        MitigationRecommendation(
            id="personal-shade-clothing",
            category="Personal Heat Protection",
            title="Seek shade and wear lightweight, breathable clothing",
            priority="medium",
            target="Outdoor commuting and daytime activities",
            impact="General preventive health guidance (not a satellite prediction)",
            description="Choosing shaded routes, wide-brimmed hats, and loose, light-colored breathable fabrics helps reduce direct solar load.",
            badge="Personal protection",
            details="Combine shaded walkways with light cotton or moisture-wicking clothing.",
            implementation_steps=[
                "Plan walking routes along tree-lined or covered sidewalks.",
                "Wear loose, light-colored, breathable clothing and a hat or umbrella outdoors.",
            ],
            reason="Practical personal sun and heat-exposure protection.",
            origin="personal_protection",
            planning_eligible=True,
            evidence=[],
            data_status="general_guidance",
        ),
        MitigationRecommendation(
            id="personal-activity-timing",
            category="Personal Heat Protection",
            title="Adjust strenuous outdoor activities during hotter hours",
            priority="medium",
            target="Outdoor exercise, fieldwork, and errands",
            impact="General preventive health guidance (not a satellite prediction)",
            description="Schedule heavy physical work or outdoor exercise for cooler morning or late afternoon hours when feasible.",
            badge="Personal protection",
            details="Pace strenuous tasks and include rest breaks in shaded or cooler spaces.",
            implementation_steps=[
                "Shift vigorous outdoor tasks to early morning or late afternoon when practical.",
                "Take scheduled rest breaks in shade if midday outdoor work is unavoidable.",
            ],
            reason="Reduces peak exertion during warmer daytime periods.",
            origin="personal_protection",
            planning_eligible=True,
            evidence=[],
            data_status="general_guidance",
        ),
        MitigationRecommendation(
            id="personal-sunscreen-uv",
            category="Personal Heat Protection",
            title="Use sunscreen for UV protection outdoors",
            priority="low",
            target="Exposed skin during outdoor daytime exposure",
            impact="UV skin protection only (does not cool the body)",
            description="Apply broad-spectrum sunscreen before spending time outdoors to protect against UV radiation. Note: sunscreen protects against UV exposure and does not lower body temperature.",
            badge="Personal protection",
            details="Reapply sunscreen as directed after sweating or extended sun exposure. The dataset does not measure UV index.",
            implementation_steps=[
                "Apply broad-spectrum sunscreen to exposed skin before going outside.",
                "Reapply every 2 hours or after heavy sweating.",
            ],
            reason="General UV-protection guidance; the active dataset does not measure UV radiation.",
            origin="personal_protection",
            planning_eligible=True,
            evidence=[],
            data_status="general_guidance",
        ),
        MitigationRecommendation(
            id="personal-cool-breaks",
            category="Personal Heat Protection",
            title="Take breaks in cooler indoor spaces with ventilation",
            priority="low",
            target="Homes, workplaces, and community buildings",
            impact="General preventive health guidance (not a satellite prediction)",
            description="Step into shaded or ventilated indoor spaces to rest and cool down after extended outdoor exposure.",
            badge="Personal protection",
            details="Use fans or cross-ventilation indoors when safe and practical.",
            implementation_steps=[
                "Take periodic indoor breaks after prolonged sun exposure.",
                "Open windows for cross-ventilation or use fans when indoor air feels stagnant.",
            ],
            reason="General preventive comfort and recovery guidance.",
            origin="personal_protection",
            planning_eligible=True,
            evidence=[],
            data_status="general_guidance",
        ),
    ]


def build_recommendations(ctx: RuleContext) -> tuple[list[MitigationRecommendation], list[str], list[str]]:
    data_recs: list[MitigationRecommendation] = []
    missing: list[str] = []
    notes: list[str] = []

    ndvi_name, ndvi = _f(ctx.features, "ndvi", "NDVI")
    ndbi_name, ndbi = _f(ctx.features, "ndbi", "NDBI")
    built_name, built = _f(ctx.features, "builtup_pct", "built_pct", "built_up_pct", "building_pct")
    road_name, road = _f(ctx.features, "road_density", "road_pct", "roads_pct")
    water_name, water = _f(ctx.features, "water_pct", "water_cover_pct")
    albedo_name, albedo = _f(ctx.features, "albedo", "surface_albedo")

    if ctx.model1_status != "available" or not _has(ctx.model1_lst_c):
        missing.append("Model 1 predicted LST (unavailable for this point/week)")
    if ctx.model2_status != "available" or not _has(ctx.model2_anomaly_c):
        missing.append("Model 2 spatial anomaly (unavailable for this point/week)")

    # A. Vegetation and tree canopy
    if _has(ndvi):
        if ndvi <= 0.25:
            data_recs.append(MitigationRecommendation(
                id="greening-low-ndvi",
                category="Vegetation & Tree Canopy",
                title="Plant shade trees and increase tree canopy cover",
                priority="high" if ndvi <= 0.15 else "medium",
                target="Exposed streets, yards, and public spaces in the selected grid",
                impact="Not quantified (no measured cooling simulation)",
                description="Model input shows low vegetation (NDVI). Planting suitable shade trees and expanding canopy cover may reduce local surface and solar exposure.",
                badge="Data-driven recommendation",
                details="Prioritize native, drought-tolerant shade trees along pedestrian paths, schoolyards, and residential streets.",
                implementation_steps=[
                    "Identify unshaded sidewalks, courtyards, and open verges in the grid area.",
                    "Select native shade-tree species suited to local soil and root space.",
                    "Establish watering and pruning maintenance for the first 1–2 years.",
                ],
                reason=f"Triggered because archived NDVI ({ndvi:.3f}) is at or below the low-vegetation threshold (<= 0.25).",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2_feature", feature=ndvi_name or "ndvi", label="NDVI (vegetation index)", value=ndvi, unit="index", note="Low NDVI indicates limited vegetation cover in model inputs.")],
                data_status="sufficient",
            ))
            data_recs.append(MitigationRecommendation(
                id="greening-corridors",
                category="Vegetation & Tree Canopy",
                title="Create vegetated green corridors where space permits",
                priority="medium",
                target="Connected street verges, alleys, and neighborhood open strips",
                impact="Not quantified (no measured cooling simulation)",
                description="Where space permits, linking street trees, shrubs, and vegetated buffers creates continuous shade and softens heat-retaining surroundings.",
                badge="Data-driven recommendation",
                details="Combine canopy trees with low shrubs or permeable planting beds along pedestrian routes.",
                implementation_steps=[
                    "Map connected public strips or wide sidewalks that can host continuous planting.",
                    "Add layered street trees and low groundcover without blocking sightlines.",
                ],
                reason=f"Supported by low NDVI ({ndvi:.3f}) indicating limited continuous vegetation cover.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2_feature", feature=ndvi_name or "ndvi", label="NDVI (vegetation index)", value=ndvi, unit="index", note="Supports expanding connected green cover.")],
                data_status="sufficient",
            ))
        else:
            data_recs.append(MitigationRecommendation(
                id="greening-protect-existing",
                category="Vegetation & Tree Canopy",
                title="Maintain and protect existing healthy tree canopy",
                priority="low",
                target="Existing vegetated pockets and mature trees in the selected grid",
                impact="Not quantified (preservation of existing cover)",
                description="NDVI indicates existing vegetation cover in this grid. Protecting mature trees and maintaining green spaces helps preserve existing shade.",
                badge="Data-driven recommendation",
                details="Avoid unnecessary tree removal during construction and maintain soil health around existing root zones.",
                implementation_steps=[
                    "Inventory mature shade trees and vegetated buffers in the area.",
                    "Protect root zones and canopy during nearby road or building works.",
                ],
                reason=f"Triggered because archived NDVI ({ndvi:.3f}) is above 0.25, indicating existing vegetation worth preserving.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2_feature", feature=ndvi_name or "ndvi", label="NDVI (vegetation index)", value=ndvi, unit="index", note="Healthy NDVI indicates existing vegetation cover.")],
                data_status="sufficient",
            ))
    else:
        missing.append("NDVI vegetation index (not available in model inputs)")

    # C. Buildings and rooftops (from NDBI or verified builtup_pct)
    built_signal = None
    built_label = None
    built_unit = None
    built_feature = None
    built_triggered = False
    built_high = False
    if _has(ndbi):
        built_signal, built_label, built_unit, built_feature = ndbi, "NDBI (built-up index)", "index", (ndbi_name or "ndbi")
        built_triggered = ndbi >= 0.05
        built_high = ndbi >= 0.15
    elif _has(built):
        if 0.0 <= built <= 100.0:
            built_signal, built_label, built_unit, built_feature = built, "Built-up percentage", "%", (built_name or "builtup_pct")
            built_triggered = built >= 50.0
            built_high = built >= 70.0
        else:
            notes.append(f"Built-up rule skipped: {built_name or 'builtup_pct'} value {built} is outside expected 0–100% range.")

    if built_signal is not None:
        if built_triggered:
            data_recs.append(MitigationRecommendation(
                id="cool-surfaces-builtup",
                category="Buildings & Rooftops",
                title="Apply cool or reflective roofing and lighter surface materials",
                priority="high" if built_high else "medium",
                target="Roofs and paved built-up surfaces in the selected grid",
                impact="Not quantified (no measured cooling simulation)",
                description="Built-up surface indicators are elevated. Cool-roof coatings, lighter roofing materials, and reflective pavements can reduce solar heat absorption.",
                badge="Data-driven recommendation",
                details="Select glare-safe, weather-resistant cool-roof coatings for flat or low-slope roofs and lighter materials for courtyards.",
                implementation_steps=[
                    "Prioritize dark or uninsulated roofs on homes, schools, and commercial buildings.",
                    "Apply reflective cool-roof coatings or lighter-colored roofing sheets where suitable.",
                    "Do not assume a specific °C reduction without local measurement.",
                ],
                reason=f"Triggered because {built_label} ({built_signal:.3f} {built_unit}) exceeds the built-up threshold.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2_feature", feature=built_feature, label=built_label, value=built_signal, unit=built_unit, note="Higher built-up intensity is associated with greater surface heat retention.")],
                data_status="sufficient",
            ))
            data_recs.append(MitigationRecommendation(
                id="building-external-shading",
                category="Buildings & Rooftops",
                title="Add external shading for exposed walls and windows",
                priority="medium",
                target="Sun-exposed building facades and windows in built-up blocks",
                impact="Not quantified (no measured cooling simulation)",
                description="External awnings, overhangs, and shading screens block solar radiation before it heats indoor spaces.",
                badge="Data-driven recommendation",
                details="Focus on west- and east-facing windows and entrances with heavy afternoon sun exposure.",
                implementation_steps=[
                    "Identify sun-exposed windows on residential and public buildings.",
                    "Install exterior awnings, louvers, or pergolas to shade glass and walls.",
                ],
                reason=f"Supported by elevated {built_label} ({built_signal:.3f} {built_unit}) in the selected grid.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2_feature", feature=built_feature, label=built_label, value=built_signal, unit=built_unit, note="Dense built-up areas benefit from facade and window shading.")],
                data_status="sufficient",
            ))
        else:
            notes.append(f"Built-up rule not triggered: {built_label} {built_signal:.3f} is below the trigger threshold.")
    else:
        missing.append("Built-up indicator (NDBI/built-up %) not available in model inputs")

    # D. Roads and paved surfaces (unverified units in active schema)
    if _has(road):
        notes.append(
            f"Road-density data rule skipped: {road_name or 'road_density'} ({road}) has no verified ratio/percentage unit in the active model schema."
        )
    else:
        missing.append("Road density / surface-material feature (not in active model schema)")

    # Model 1 absolute LST
    if _has(ctx.model1_lst_c):
        if ctx.model1_lst_c >= 35.0:
            data_recs.append(MitigationRecommendation(
                id="heat-exposure-management",
                category="Buildings & Rooftops",
                title="Prioritize heat-exposure reduction and indoor ventilation",
                priority="high" if ctx.model1_lst_c >= 38.0 else "medium",
                target="Selected grid area with elevated Model 1 surface temperature",
                impact="Not quantified (no measured cooling simulation)",
                description="Model 1 estimates elevated weekly land surface temperature for this grid/week. Combine outdoor shading with building ventilation and cool-roof measures.",
                badge="Data-driven recommendation",
                details="Model 1 is an independent satellite LST estimate (not air temperature). Calibration status is reported separately.",
                implementation_steps=[
                    "Combine outdoor shade structures with cool-surface upgrades on priority buildings.",
                    "Support natural cross-ventilation in homes and public rooms during cooler hours.",
                ],
                reason=f"Triggered because Model 1 predicted LST ({ctx.model1_lst_c:.2f} °C) is >= 35.0 °C.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model1", feature="predicted_lst_c", label="Model 1 predicted LST", value=ctx.model1_lst_c, unit="°C", note="Elevated satellite LST for the selected week (independent from Model 2).")],
                data_status="sufficient",
            ))
        else:
            notes.append(f"High-LST rule not triggered: Model 1 LST {ctx.model1_lst_c:.2f}°C is below threshold (>= 35.0°C).")

    # E. Spatial heat anomaly (Model 2 independent)
    if _has(ctx.model2_anomaly_c):
        if ctx.model2_anomaly_c >= 0.5:
            data_recs.append(MitigationRecommendation(
                id="anomaly-hotspot-priority",
                category="Spatial Heat Anomaly",
                title="Prioritize inspection and mitigation in this warmer grid",
                priority="high" if ctx.model2_anomaly_c >= 1.5 else "medium",
                target="Selected grid area warmer than surrounding city reference",
                impact="Not quantified (no measured cooling simulation)",
                description="Model 2 indicates this grid is warmer than the city reference for the selected week. Prioritize local shade, surface, and vegetation checks here.",
                badge="Data-driven recommendation",
                details="Model 2 spatial anomaly is independent from Model 1 absolute LST and reflects relative local difference.",
                implementation_steps=[
                    "Inspect exposed surfaces, unshaded walkways, and dense roofs in this grid.",
                    "Prioritize shade canopies and tree-planting projects where people gather.",
                ],
                reason=f"Triggered because Model 2 spatial anomaly (+{ctx.model2_anomaly_c:.2f} °C) is >= +0.5 °C.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2", feature="predicted_anomaly_c", label="Model 2 spatial anomaly", value=ctx.model2_anomaly_c, unit="°C", note="Positive anomaly means warmer than city weekly reference.")],
                data_status="sufficient",
            ))
        elif ctx.model2_anomaly_c <= -0.5:
            data_recs.append(MitigationRecommendation(
                id="anomaly-cooler-context",
                category="Spatial Heat Anomaly",
                title="Preserve local cooling advantages while maintaining heat safety",
                priority="low",
                target="Selected grid area cooler than city weekly reference",
                impact="Not quantified (relative comparison only)",
                description="Model 2 indicates this grid is cooler than the city reference, but cooler relative to the city does not mean heat-safe during warm days. Maintain existing shade and vegetation.",
                badge="Data-driven recommendation",
                details="Continue protecting trees and permeable surfaces while following general sun and heat safety practices.",
                implementation_steps=[
                    "Preserve existing trees, gardens, and permeable areas that support cooler local surfaces.",
                    "Continue routine personal sun and hydration precautions during warm afternoons.",
                ],
                reason=f"Triggered because Model 2 spatial anomaly ({ctx.model2_anomaly_c:.2f} °C) is <= -0.5 °C.",
                origin="data_driven",
                planning_eligible=True,
                evidence=[MitigationEvidence(source="model2", feature="predicted_anomaly_c", label="Model 2 spatial anomaly", value=ctx.model2_anomaly_c, unit="°C", note="Cooler than city reference, not a guarantee of thermal safety.")],
                data_status="sufficient",
            ))
        else:
            notes.append(f"Anomaly rule not triggered: Model 2 anomaly {ctx.model2_anomaly_c:.2f}°C is near city average (-0.5°C to +0.5°C).")

    if _has(water):
        notes.append(
            f"Water-sensitive rule skipped: {water_name or 'water_pct'} ({water}) has no verified ratio/percentage unit in the active model schema."
        )
    if _has(albedo):
        notes.append(
            f"Albedo rule skipped: {albedo_name or 'albedo'} ({albedo}) is not verified in the active model schema."
        )

    order = {"high": 0, "medium": 1, "low": 2}
    data_recs.sort(key=lambda r: (order.get(r.priority, 9), r.title))

    if not data_recs:
        notes.append("No data-driven threshold was triggered; contextual prevention and personal-protection guidance remain available.")

    combined = [*data_recs, *_contextual_recommendations(), *_personal_protection_recommendations()]
    seen: set[str] = set()
    unique: list[MitigationRecommendation] = []
    for rec in combined:
        if rec.id in seen:
            continue
        seen.add(rec.id)
        unique.append(rec)

    return unique, sorted(set(missing)), notes
