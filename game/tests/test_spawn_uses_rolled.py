"""Unit tests for spawn_generic_stats deterministic rolling under growth_seed."""
from __future__ import annotations

from app.modes import spawn_generic_stats


def test_spawn_l1_returns_class_base() -> None:
    stats = spawn_generic_stats("swordsman", start_level=1)
    assert stats == {
        "hp": 45, "atk": 18, "def": 12, "matk": 4, "mdef": 6,
        "mov": 5, "attack_range": 1,
    }


def test_spawn_with_same_seed_is_deterministic() -> None:
    a = spawn_generic_stats("warlock", start_level=10, growth_seed=42)
    b = spawn_generic_stats("warlock", start_level=10, growth_seed=42)
    assert a == b


def test_spawn_with_different_seeds_diverges() -> None:
    a = spawn_generic_stats("warlock", start_level=10, growth_seed=1)
    b = spawn_generic_stats("warlock", start_level=10, growth_seed=2)
    # Both will roll >0 for some stat; the deltas should differ.
    assert a != b


def test_spawn_growth_seed_drives_rng_directly() -> None:
    """The same seed gives the same result whether via growth_seed or via rng injection."""
    import random
    from app.modes import spawn_generic_stats
    a = spawn_generic_stats("swordsman", start_level=15, growth_seed=99)
    rng = random.Random(99)
    b = spawn_generic_stats("swordsman", start_level=15, rng=rng)
    assert a == b


def test_spawn_at_higher_level_grows_some_stats() -> None:
    """Going from L1 to L10, at least one stat should grow for most classes."""
    l1 = spawn_generic_stats("knight", start_level=1, growth_seed=7)
    l10 = spawn_generic_stats("knight", start_level=10, growth_seed=7)
    grown = sum(1 for k in ("hp", "atk", "def", "matk", "mdef") if l10[k] > l1[k])
    # Knight: hp 80, atk 45, def 35 — all ≥35% — over 9 rolls, at
    # least one of these will almost surely hit.  Allow a 1/100 flake.
    assert grown >= 1, f"L10 - L1 deltas: {l1} -> {l10}"


def test_spawn_caps_respected() -> None:
    """After 100 level-ups, no stat exceeds STAT_CAPS."""
    from app.progression.policies import STAT_CAPS
    s = spawn_generic_stats("berserker", start_level=100, growth_seed=1234)
    for k, cap in STAT_CAPS.items():
        if k == "mov":
            continue  # mov growth is 0 for most classes
        assert s[k] <= cap, f"{k} = {s[k]} > cap {cap}"


def test_free_mode_hero_override_does_not_double_grow() -> None:
    """Regression guard: when a map unit matches hero.base_class_id at L10,
    fields with override=None must reset to base class L1 before hero rolling,
    never double-growing on top of generic L10 stats.
    """
    from types import SimpleNamespace
    from app.classes.units import get as get_class
    from app.routes.game import _apply_hero_overrides

    warlock = get_class("warlock")
    # Simulate a generic warlock pre-grown to L10 with an inflated atk (say 25)
    unit = SimpleNamespace(
        id=1, player_id=1, unit_type="warlock", hero_id=None, name="术士",
        level=10, growth_seed=123, x=0, y=0,
        hp=60, max_hp=60, atk=25, def_=18, matk=38, mdef=24, mov=5, mp=5,
        skills=list(warlock.default_skills),
    )
    player = SimpleNamespace(id=1, color="red")
    _apply_hero_overrides(
        [unit],
        [{"color": "red", "x": 0, "y": 0, "hero_id": "yuanying"}],
        [player],
    )
    # Yuanying has atk_override=None; atk must reset to warlock.base_atk (6)
    # and then roll once from L1->L10, matching RolledGrowthPolicy directly
    # (never starting from the pre-grown 25!).
    import random
    from app.classes.heroes import get as get_hero
    from app.progression.policies import RolledGrowthPolicy

    policy = RolledGrowthPolicy()
    expected = policy.stat_at_level(
        baseline_=policy.baseline(class_profile=warlock, hero_profile=get_hero("yuanying")),
        level=10,
        rng=random.Random("hero:yuanying:123"),
    )
    assert unit.atk == expected["atk"]
    assert unit.atk < 25
