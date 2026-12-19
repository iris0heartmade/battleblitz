"""Knight — 骑士 · 高机动双连击."""
from app.classes.units.base import BaseUnitClass


class Knight(BaseUnitClass):
    type_id = "knight"
    display_cn = "骑士"
    display_en = "Knight"
    glyph = "骑"

    base_hp = 50
    base_atk = 20
    base_def = 10
    base_mov = 6

    # Magic stats — physical unit, low magic offense/defense.
    base_matk = 4
    base_mdef = 6
    attack_kind = "physical"

    default_skills = ["double_strike"]
    attack_range = 1
    can_move_after_action = True

    strong_against = ["archer"]

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 80, 'atk': 45, 'def': 35, 'matk': 20, 'mdef': 20, 'mov': 0}
