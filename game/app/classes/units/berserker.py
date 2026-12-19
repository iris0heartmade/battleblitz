"""Berserker — 狂战士(Phase 2 §2 generic T2)。

Warrior 转职。数值按 FE8 L10 expected 1:1 校准(Berserker L10):
  base_hp 48 / base_atk 28 / base_def 8 / base_mov 4 / 攻击射程 1
  极端 Atk + 中等 Def — 玻璃大炮型近战。
"""
from app.classes.units.base import BaseUnitClass


class Berserker(BaseUnitClass):
    type_id = "berserker"
    display_cn = "狂战士"
    display_en = "Berserker"
    glyph = "狂"

    # Rebalanced T2 glass-cannon bruiser (promoted Warrior)
    base_hp = 60
    base_atk = 30
    base_def = 10
    base_mov = 5

    # Magic stats — physical, low magic resistance
    base_matk = 4
    base_mdef = 6

    default_skills = []
    attack_range = 1
    min_attack_range = 0
    can_move_after_action = False  # 持斧不动弹
    ignores_line_of_sight = False
    attack_kind = "physical"

    strong_against = []

    # Per-stat growth rates (%).  See app.progression.policies.RolledGrowthPolicy.
    class_growth_rates = {'hp': 90, 'atk': 65, 'def': 30, 'matk': 15, 'mdef': 20, 'mov': 0}
