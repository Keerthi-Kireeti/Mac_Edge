import re
import sys
from pathlib import Path


def analyze(path):
    path = Path(path)
    scope = []
    vars = {}
    values = {}
    toggles = {}
    width_by_id = {}
    hierarchy_by_id = {}
    end_time = 0

    def full_name(ref, leaf):
        prefix = ".".join(scope)
        return f"{prefix}.{leaf}" if prefix else leaf

    for line in path.read_text(errors="replace").splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("$scope"):
            parts = line.split()
            if len(parts) >= 3:
                scope.append(parts[2])
        elif line == "$upscope":
            if scope:
                scope.pop()
        elif line.startswith("$var"):
            parts = line.split()
            if len(parts) >= 5:
                try:
                    width = int(parts[2])
                except ValueError:
                    continue
                code = parts[3]
                leaf = parts[4]
                full = full_name(code, leaf)
                vars[code] = full
                width_by_id[code] = width
                hierarchy_by_id[code] = ".".join(scope)
                values[code] = None
                toggles[code] = 0
        elif line.startswith("#"):
            try:
                end_time = int(line[1:])
            except ValueError:
                pass
        elif line.startswith("b"):
            parts = line.split()
            if len(parts) == 2:
                code = parts[1]
                value = parts[0][1:]
                if code not in values:
                    continue
                previous = values[code]
                if previous is not None:
                    p = previous.zfill(width_by_id[code])
                    n = value.zfill(width_by_id[code])
                    toggles[code] += sum(
                        1 for a, b in zip(p, n)
                        if a in "01" and b in "01" and a != b
                    )
                values[code] = value
        elif len(line) >= 2 and line[0] in "01xz":
            code = line[1:]
            value = line[0]
            if code not in values:
                continue
            previous = values[code]
            if previous is not None and previous in "01" and value in "01" and previous != value:
                toggles[code] += 1
            values[code] = value

    return end_time, vars, hierarchy_by_id, toggles, width_by_id


def print_summary(path, output_csv):
    end_time, vars, hierarchy, toggles, widths = analyze(path)
    rows = {}
    for code, total in toggles.items():
        h = hierarchy[code]
        rows.setdefault(h, [0, 0, 0])
        rows[h][0] += total
        rows[h][1] += widths[code]
        rows[h][2] += 1

    duration_ns = end_time / 1000.0 if end_time else 0.0
    lines = ["hierarchy,variable_count,net_width_sum,bit_transitions,transitions_per_ns"]
    for h in sorted(rows):
        count, net_width, var_count = rows[h][1], rows[h][1], rows[h][2]
        total = rows[h][0]
        rate = total / duration_ns if duration_ns else 0.0
        lines.append(f'"{h}",{var_count},{net_width},{total},{rate:.6f}')

    Path(output_csv).write_text("\n".join(lines) + "\n")
    print(f"{path}: duration_ns={duration_ns:.3f}")
    print("\n".join(lines))


if __name__ == "__main__":
    if len(sys.argv) != 3:
        raise SystemExit("usage: analyze_phase4_vcd.py input.vcd output.csv")
    print_summary(sys.argv[1], sys.argv[2])
