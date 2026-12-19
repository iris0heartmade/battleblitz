"""Sage - promoted warlock with deeper MP and stronger magic output."""
from app.classes.units.base import BaseUnitClass


class Sage(BaseUnitClass):
    type_id = "sage"
    display_cn = "贤者"
    display_en = "Sage"
    glyph = "贤"

    base_hp = 48
    base_atk = 8
    base_def = 10
    base_mov = 6

    base_matk = 29
    base_mdef = 18
    attack_kind = "magic"

    default_skills = ["arcane_strike"]
    attack_range = 3
    min_attack_range = 0
    can_move_after_action = False

    strong_against = []

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 65, 'atk': 25, 'def': 25, 'matk': 65, 'mdef': 55, 'mov': 0}
