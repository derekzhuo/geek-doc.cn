import json
import sys
from collections import Counter
from pathlib import Path

EXPECTED_STATES = {"IDLE", "BUSY", "FAIL1", "FAIL2", "RECOVER", "DONE"}
EXPECTED_TRANSITIONS = {
    "IDLE->BUSY",
    "IDLE->RECOVER",
    "BUSY->DONE",
    "BUSY->FAIL1",
    "FAIL1->DONE",
    "FAIL1->FAIL2",
    "FAIL2->RECOVER",
    "FAIL2->IDLE",
    "RECOVER->DONE",
    "RECOVER->FAIL1",
    "DONE->IDLE",
}
EXPECTED_SCENARIO = "double_fail_recover_success"
TARGET = ["FAIL1", "FAIL2", "RECOVER", "DONE"]


def recompute(vectors):
    states = set()
    transitions = Counter()
    scenario_hits = 0
    for vector in vectors:
        history = vector["history"]
        if not history:
            raise ValueError(f"empty history in {vector.get('name', '<unnamed>')}")
        states.update(history)
        transitions.update(
            f"{previous}->{current}"
            for previous, current in zip(history, history[1:])
        )
        scenario_hits += sum(
            history[index:index + len(TARGET)] == TARGET
            for index in range(len(history) - len(TARGET) + 1)
        )
    return states, dict(sorted(transitions.items())), scenario_hits


def integrity_errors(data, states, transitions, scenario_hits):
    errors = []
    if set(data["states"]) != states:
        errors.append("states")
    if data["transitions"] != transitions:
        errors.append("transitions")
    if data["scenario_hits"] != scenario_hits:
        errors.append(
            f"scenario_hits reported={data['scenario_hits']} recomputed={scenario_hits}"
        )
    if data["scenario_pattern"] != TARGET:
        errors.append("scenario_pattern")
    if data["scenario"] != EXPECTED_SCENARIO:
        errors.append("scenario")
    return errors


def main():
    path = Path(sys.argv[1])
    data = json.loads(path.read_text(encoding="utf-8"))
    try:
        states, transitions, scenario_hits = recompute(data["vectors"])
        integrity = integrity_errors(data, states, transitions, scenario_hits)
    except (KeyError, TypeError, ValueError) as error:
        print(f"RESULT INVALID malformed_history error={error}")
        return 3

    missing_states = sorted(EXPECTED_STATES - states)
    missing_transitions = sorted(EXPECTED_TRANSITIONS - set(transitions))
    extra_states = sorted(states - EXPECTED_STATES)
    extra_transitions = sorted(set(transitions) - EXPECTED_TRANSITIONS)
    scenario_missing = scenario_hits == 0

    print(f"REPORT mode={data['mode']} source={path}")
    print(f"STATES covered={len(states)}/{len(EXPECTED_STATES)} missing={missing_states}")
    print(
        f"TRANSITIONS covered={len(transitions)}/{len(EXPECTED_TRANSITIONS)} "
        f"missing={missing_transitions}"
    )
    print(
        f"SCENARIO {EXPECTED_SCENARIO} hits={scenario_hits} "
        f"required_pattern={'/'.join(TARGET)} scope=within_vector"
    )
    print(f"UNDECLARED states={extra_states} transitions={extra_transitions}")

    if integrity:
        print(f"INTEGRITY FAIL fields={'; '.join(integrity)}")
        print("RESULT INVALID collector report disagrees with segmented histories")
        return 3
    if extra_states or extra_transitions or missing_states or missing_transitions or scenario_missing:
        missing = []
        if missing_states:
            missing.append("states")
        if missing_transitions:
            missing.append("transitions")
        if scenario_missing:
            missing.append(EXPECTED_SCENARIO)
        print(f"RESULT GAP missing={','.join(missing)}")
        return 2
    print("RESULT PASS all declared states/transitions and target scenario covered")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
