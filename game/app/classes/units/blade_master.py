"""Blade Master - promoted swordsman with stronger duel presence."""
from app.classes.units.base import BaseUnitClass


class BladeMaster(BaseUnitClass):
    type_id = "blade_master"
    display_cn = "剑圣"
    display_en = "Blade Master"
    glyph = "圣"

    base_hp = 56
    base_atk = 26
    base_def = 15
    base_mov = 6

    base_matk = 4
    base_mdef = 10
    attack_kind = "physical"

    default_skills = ["double_strike"]
    attack_range = 1
    can_move_after_action = True

    strong_against = ["knight"]

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 80, 'atk': 55, 'def': 40, 'matk': 25, 'mdef': 30, 'mov': 0}
