from pathlib import Path

MIB = 1024 * 1024
CGROUP = Path("/sys/fs/cgroup")


def mib_from(field: str) -> float | None:
    path = CGROUP / field
    if path.is_file():
        value = path.read_text().strip()
        if value.isdecimal():
            return int(value) / MIB
    return None


limit = mib_from("memory.max")
if limit is not None:
    print(f"Лимит ядра: {limit:.0f} МиБ")

blocks = []
for step in range(1, 7):
    blocks.append(bytearray(b"x") * (16 * MIB))
    current = mib_from("memory.current")
    usage = f" | учтено: {current:.1f} МиБ" if current is not None else ""
    print(f"Данные: {step * 16} МиБ{usage}")

print("Готово")
