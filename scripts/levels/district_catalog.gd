class_name DistrictCatalog
extends RefCounted

# Release 21C: Architectural District Catalog — 3 themed campaign districts
# (5 named buildings each = 15 canonical stages) + endless District 4+ scaling.
# Pure RefCounted module (zero Node dependencies, zero side effects).

const STAGES_PER_DISTRICT: int = 5

const DISTRICTS: Array[Dictionary] = [
	{
		"district_id": "old_mill",
		"district_num": 1,
		"district_name": "The Old Mill",
		"theme": "Timber & Stone Foundations",
		"buildings": [
			{
				"building_name": "Storage Shed",
				"mechanic_hint": "Breach twin stone arches & timber loft supports to trigger cascading collapses",
			},
			{
				"building_name": "Lumber Warehouse",
				"mechanic_hint": "Shatter brick furnace piers & chain Rocket Tanks across the casting yard",
			},
			{
				"building_name": "Timber Sawmill",
				"mechanic_hint": "Arc Lightning along steel gantries & snap overhead cranes into core vaults",
			},
			{
				"building_name": "Industrial Timber Complex",
				"mechanic_hint": "Sever quarry crane cables & collapse the 3-span stone viaduct",
			},
			{
				"building_name": "Grand Timber Mill",
				"mechanic_hint": "District Finale — Topple the four-column colonnade & shatter the central citadel",
			},
		],
	},
	{
		"district_id": "downtown",
		"district_num": 2,
		"district_name": "Downtown",
		"theme": "Concrete, Glass & Structural Framing",
		"buildings": [
			{
				"building_name": "Residential Townhouse",
				"mechanic_hint": "Ride chasm bumpers & break skybridge piers to isolate upper stories",
			},
			{
				"building_name": "Apartment Complex",
				"mechanic_hint": "Open ground-floor colonnades to drop soaring perimeter towers",
			},
			{
				"building_name": "Parking Garage",
				"mechanic_hint": "Exploit acoustic Resonance Crystals & load-bearing columns on every deck",
			},
			{
				"building_name": "Office Building",
				"mechanic_hint": "Punch through glass curtain walls & steel-framed floors into core shafts",
			},
			{
				"building_name": "Corporate Skyscraper",
				"mechanic_hint": "District Finale — Sever all four load-bearing megacolumns to collapse the tower",
			},
		],
	},
	{
		"district_id": "heavy_industry",
		"district_num": 3,
		"district_name": "Heavy Industry",
		"theme": "Reinforced Steel, Conduits & Megastructures",
		"buildings": [
			{
				"building_name": "Manufacturing Plant",
				"mechanic_hint": "Detach spinning exhaust rotors to saw through neighboring reinforced walls",
			},
			{
				"building_name": "Steelworks",
				"mechanic_hint": "Surge Copper Conduits with Lightning to detonate buried fuel silos",
			},
			{
				"building_name": "Chemical Refinery",
				"mechanic_hint": "Use high-velocity strikes against Speed Armor & Frost against Magma Slag",
			},
			{
				"building_name": "Power Station",
				"mechanic_hint": "Drop Shield Generators & chain-detonate pressurized Rocket Tanks",
			},
			{
				"building_name": "Industrial Megacomplex",
				"mechanic_hint": "District Finale — Dismantle the armored megastructure deck by deck",
			},
		],
	},
]

const ENDLESS_BUILDING_TEMPLATES: Array[String] = [
	"Frontier Depot",
	"Alloy Foundry",
	"Skybridge Spire",
	"Citadel Bastion",
	"Apex Megacomplex",
]

const ENDLESS_HINTS: Array[String] = [
	"Breach reinforced perimeter piers to trigger chain-reaction collapses",
	"Surge Copper Conduits & snap overhead cranes into armored vaults",
	"Combine elemental reactions with high-penetration strikes to crack Alloy plating",
	"Tear loose industrial rotors & drop twin towers onto inner cores",
	"District Finale — Shatter load-bearing megacolumns to bring down the sector",
]


static func get_stage_info(stage_idx: int) -> Dictionary:
	var s: int = maxi(0, stage_idx)
	var d_idx: int = s / STAGES_PER_DISTRICT
	var slot: int = s % STAGES_PER_DISTRICT
	var stage_in_district: int = slot + 1
	var is_finale: bool = (stage_in_district == STAGES_PER_DISTRICT)

	if d_idx < DISTRICTS.size():
		var dist: Dictionary = DISTRICTS[d_idx]
		var buildings: Array = dist["buildings"]
		var bldg: Dictionary = buildings[slot]
		return {
			"district_id": String(dist["district_id"]),
			"district_num": int(dist["district_num"]),
			"district_name": String(dist["district_name"]),
			"stage_in_district": stage_in_district,
			"building_name": String(bldg["building_name"]),
			"mechanic_hint": String(bldg["mechanic_hint"]),
			"is_district_finale": is_finale,
		}

	var district_num: int = d_idx + 1
	return {
		"district_id": "endless_d%d" % district_num,
		"district_num": district_num,
		"district_name": "Sector %d — Apex Frontier" % district_num,
		"stage_in_district": stage_in_district,
		"building_name": "%s %d-%d" % [ENDLESS_BUILDING_TEMPLATES[slot], district_num, stage_in_district],
		"mechanic_hint": ENDLESS_HINTS[slot],
		"is_district_finale": is_finale,
	}


static func get_district_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for dist: Dictionary in DISTRICTS:
		var buildings_copy: Array[Dictionary] = []
		var raw_buildings: Array = dist["buildings"]
		for i: int in range(raw_buildings.size()):
			var b: Dictionary = raw_buildings[i]
			buildings_copy.append({
				"stage_in_district": i + 1,
				"building_name": String(b["building_name"]),
				"mechanic_hint": String(b["mechanic_hint"]),
				"is_district_finale": (i + 1 == STAGES_PER_DISTRICT),
			})
		out.append({
			"district_id": String(dist["district_id"]),
			"district_num": int(dist["district_num"]),
			"district_name": String(dist["district_name"]),
			"theme": String(dist["theme"]),
			"buildings": buildings_copy,
		})
	return out


static func apply_to_metadata(meta: VoxelTypes.StageMetadata, stage_idx: int) -> VoxelTypes.StageMetadata:
	if meta == null:
		return null
	var info: Dictionary = get_stage_info(stage_idx)
	meta.district_id = String(info["district_id"])
	meta.district_name = "District %d · %s" % [int(info["district_num"]), String(info["district_name"])]
	meta.district_building_name = String(info["building_name"])
	meta.district_mechanic = String(info["mechanic_hint"])
	return meta
