"""Paladin - promoted knight with improved mobility and durability."""
from app.classes.units.base import BaseUnitClass


class Paladin(BaseUnitClass):
    type_id = "paladin"
    display_cn = "圣骑士"
    display_en = "Paladin"
    glyph = "圣"

    base_hp = 62
    base_atk = 27
    base_def = 15
    base_mov = 6

    base_matk = 4
    base_mdef = 10
    attack_kind = "physical"

    default_skills = ["double_strike"]
    attack_range = 1
    can_move_after_action = True

    strong_against = ["archer"]

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 85, 'atk': 55, 'def': 45, 'matk': 25, 'mdef': 25, 'mov': 0}
