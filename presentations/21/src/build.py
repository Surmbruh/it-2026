from html import escape
from os import getenv
from pathlib import Path

from app import DELIVERY_FEE, FREE_DELIVERY_THRESHOLD, calculate_order

SCENARIOS = [
    ("Платная доставка", 1000, 1, 10),
    ("Бесплатная доставка", 850, 2, 10),
    ("Ровно на пороге", 750, 2, 0),
    ("Скидка опускает сумму ниже порога", 750, 2, 10),
]


def render_row(label: str, unit_price: int, quantity: int, percent: int) -> str:
    order = calculate_order(unit_price, quantity, percent)
    return (
        f"<tr><th scope='row'>{escape(label)}</th>"
        f"<td>{unit_price} × {quantity}</td><td>{order.discount} ₽ ({percent}%)</td>"
        f"<td>{order.delivery} ₽</td><td><strong>{order.total} ₽</strong></td></tr>"
    )


def main() -> None:
    rows = "\n".join(render_row(*scenario) for scenario in SCENARIOS)
    commit = escape(getenv("GITHUB_SHA", "local")[:7])
    output = Path("dist")
    output.mkdir(exist_ok=True)
    (output / "index.html").write_text(
        f"""<!doctype html>
<html lang="ru">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Расчёт заказа — демонстрация CI/CD</title>
<style>
body {{ background: #edf5fb; color: #142d46; font: 1.05rem system-ui; margin: 0; }}
main {{ max-width: 62rem; margin: 8vh auto; padding: 1.5rem; }}
h1 {{ font-size: clamp(2rem, 5vw, 3.5rem); margin: 0; }}
.table-wrap {{ overflow-x: auto; margin: 2rem 0; }}
table {{ border-collapse: collapse; width: 100%; background: white; }}
th, td {{ text-align: left; padding: .8rem 1rem; border-bottom: 1px solid #d6e4f0; }}
thead {{ background: #163f67; color: white; }}
strong {{ color: #145a93; }}
</style>
</head>
<body><main>
<h1>Расчёт заказа</h1>
<p>Доставка стоит {DELIVERY_FEE} ₽. При сумме от {FREE_DELIVERY_THRESHOLD} ₽ после скидки доставка бесплатна.</p>
<div class="table-wrap">
<table>
<thead><tr><th>Сценарий</th><th>Цена × количество</th><th>Скидка</th><th>Доставка</th><th>Итого</th></tr></thead>
<tbody>{rows}</tbody>
</table>
</div>
<p>Коммит: <code>{commit}</code></p>
</main></body>
</html>
""",
        encoding="utf-8",
    )


if __name__ == "__main__":
    main()
