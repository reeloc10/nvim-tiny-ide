# File: timer.py
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""CLI countdown timer and stopwatch utility."""

import argparse
import math
import sys
import time

# ANSI colors follow the conventions used by tiny_debugger.py.
RESET = "\033[0m"
RED = "\033[31m"
GREEN = "\033[32m"
YELLOW = "\033[33m"
CYAN = "\033[36m"


def format_duration(seconds):
    """Format a duration in seconds as MM:SS or HH:MM:SS."""
    total_seconds = max(0, int(seconds))
    hours, remainder = divmod(total_seconds, 3600)
    minutes, seconds = divmod(remainder, 60)

    if hours:
        return f"{hours:02d}:{minutes:02d}:{seconds:02d}"
    return f"{minutes:02d}:{seconds:02d}"


def show_time(label, seconds, color):
    """Render a colored single-line timer or stopwatch update to stdout."""
    sys.stdout.write(
        f"\r{color}{label}: {format_duration(seconds)}{RESET}"
    )
    sys.stdout.flush()


def run_timer(duration):
    """Count down from duration seconds until zero."""
    deadline = time.monotonic() + duration

    while True:
        remaining = max(0, deadline - time.monotonic())
        display_seconds = math.ceil(remaining)

        if remaining < 10:
            color = RED
        elif remaining < 60:
            color = YELLOW
        else:
            color = GREEN

        show_time("Timer", display_seconds, color)

        if remaining <= 0:
            break

        time.sleep(min(1, remaining))

    # Send one terminal bell when the countdown expires.
    sys.stdout.write(f"\n\a{RED}Timer expired.{RESET}\n")
    sys.stdout.flush()


def run_stopwatch():
    """Count elapsed time upward until interrupted with Ctrl-C."""
    start = time.monotonic()

    try:
        while True:
            elapsed = time.monotonic() - start
            show_time("Stopwatch", elapsed, CYAN)
            time.sleep(max(0.01, 1 - elapsed % 1))
    except KeyboardInterrupt:
        elapsed = time.monotonic() - start
        sys.stdout.write("\n")
        print(f"{GREEN}Stopwatch stopped at {format_duration(elapsed)}.{RESET}")


def positive_seconds(value):
    """Parse and validate a positive finite number of seconds."""
    try:
        seconds = float(value)
    except ValueError as exc:
        raise argparse.ArgumentTypeError("seconds must be a number") from exc

    if not math.isfinite(seconds) or seconds <= 0:
        raise argparse.ArgumentTypeError("seconds must be greater than zero")
    return seconds


def main():
    """Parse CLI arguments and run timer or stopwatch mode."""
    parser = argparse.ArgumentParser(
        description="Run a colored countdown timer or stopwatch."
    )
    subparsers = parser.add_subparsers(dest="mode", required=True)

    timer_parser = subparsers.add_parser("timer", help="count down to zero")
    timer_parser.add_argument("seconds", type=positive_seconds)

    subparsers.add_parser("stopwatch", help="count up until Ctrl-C")

    args = parser.parse_args()

    if args.mode == "timer":
        run_timer(args.seconds)
    else:
        run_stopwatch()


if __name__ == "__main__":
    main()
