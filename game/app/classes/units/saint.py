"""Saint - promoted healer with stronger support and serviceable magic."""
from app.classes.units.base import BaseUnitClass


class Saint(BaseUnitClass):
    type_id = "saint"
    display_cn = "圣者"
    display_en = "Saint"
    glyph = "圣"

    base_hp = 48
    base_atk = 6
    base_def = 11
    base_mov = 6

    base_matk = 20
    base_mdef = 20
    attack_kind = "magic"

    default_skills = ["heal"]
    attack_range = 3
    min_attack_range = 0
    can_move_after_action = False

    strong_against = []

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 70, 'atk': 20, 'def': 30, 'matk': 50, 'mdef': 65, 'mov': 0}
