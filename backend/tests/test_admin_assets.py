from pathlib import Path


ADMIN_SCRIPT = Path(__file__).parents[1] / "admin" / "app.js"


def test_add_truck_handler_captures_form_before_await() -> None:
    script = ADMIN_SCRIPT.read_text(encoding="utf-8")

    assert "const form = event.currentTarget;" in script
    assert "form.reset();" in script
