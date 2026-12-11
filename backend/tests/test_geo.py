"""Tile counts and sunrise/sunset. Author: yangrandeza. MIT License."""

from datetime import datetime, timezone

from app.geo import bbox_tile_count, is_daytime


def test_world_tile_counts_are_exact():
    assert bbox_tile_count(-180, -85, 180, 85, 0, 0) == 1
    assert bbox_tile_count(-180, -85, 180, 85, 1, 1) == 4
    assert bbox_tile_count(-180, -85, 180, 85, 0, 2) == 1 + 4 + 16


def test_daytime_equator_and_sao_paulo():
    assert is_daytime(0, 0, datetime(2026, 6, 21, 12, 0, tzinfo=timezone.utc)) is True
    assert is_daytime(0, 0, datetime(2026, 6, 21, 0, 0, tzinfo=timezone.utc)) is False
    # Noon and midnight in São Paulo (UTC-3) on a December day.
    assert is_daytime(-23.55, -46.63, datetime(2026, 12, 11, 15, 0, tzinfo=timezone.utc)) is True
    assert is_daytime(-23.55, -46.63, datetime(2026, 12, 11, 3, 0, tzinfo=timezone.utc)) is False


def test_polar_day_and_night():
    june = datetime(2026, 6, 21, 12, 0, tzinfo=timezone.utc)
    december = datetime(2026, 12, 21, 12, 0, tzinfo=timezone.utc)
    assert is_daytime(89, 0, june) is True
    assert is_daytime(89, 0, datetime(2026, 6, 21, 0, 0, tzinfo=timezone.utc)) is True
    assert is_daytime(89, 0, december) is False
