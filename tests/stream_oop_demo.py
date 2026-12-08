# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 reeloc10
"""Demonstration of classes, dataclasses, and filter predicates for stream telemetry."""

from collections.abc import Callable
from dataclasses import dataclass
from enum import Enum, auto
import sys
import time

# Declare a global configuration dictionary
CONFIG_VERSION = "development"
ACTIVE_STREAM_CHANNELS = ["Twitch"]


class LogLevel(Enum):
    """Severity levels for stream telemetry output."""

    INFO = auto()
    METRIC = auto()
    DEBUG = auto()


@dataclass
class TelemetryPacket:
    """Single telemetry measurement emitted by a source."""

    source: str
    metric_type: str
    value: float
    unit: str


class StreamComponent:
    """Base class demonstrating inheritance and encapsulation."""

    def __init__(self, name: str) -> None:
        self.name = name
        self._active = True

    def deactivate(self) -> None:
        """Disable emission for this component."""
        self._active = False

    def emit(self, level: LogLevel, message: str) -> None:
        """Write a formatted log line when the component is active."""
        if not self._active:
            return
        prefix = f"\033[35m[{self.name}]\033[0m \033[36m[{level.name}]\033[0m"
        sys.stdout.write(f"{prefix} {message}\n")
        sys.stdout.flush()


class TelemetryEngine(StreamComponent):
    """Derived telemetry processor utilizing functional lambdas and higher-order filtering."""

    def __init__(self) -> None:
        super().__init__("TelemetryEngine")
        self._packets: list[TelemetryPacket] = []

    def ingest(self, packet: TelemetryPacket) -> None:
        """Store a telemetry packet and emit a metric log entry."""
        self._packets.append(packet)
        self.emit(
            LogLevel.METRIC,
            f"Recorded {packet.metric_type} = {packet.value}{packet.unit} from {packet.source}",
        )

    def filter_high_temps(self, threshold: float) -> list[TelemetryPacket]:
        """Return packets with Temp readings above threshold."""
        # Functional lambda filtering for high-value metrics
        is_hot: Callable[[TelemetryPacket], bool] = (
            lambda p: p.metric_type == "Temp" and p.value > threshold
        )
        return list(filter(is_hot, self._packets))


def main() -> None:
    """Run a sample telemetry ingestion and filtering pipeline."""
    engine = TelemetryEngine()
    engine.emit(LogLevel.INFO, "Initializing OOP & Functional Python stream pipeline...")
    time.sleep(0.4)

    # Simulate incoming telemetry structs
    packets = [
        TelemetryPacket("GPU-0", "Temp", 42.5, "°C"),
        TelemetryPacket("CPU-0", "Temp", 68.2, "°C"),
        TelemetryPacket("RAM-0", "Usage", 34.0, "%"),
    ]

    for pkt in packets:
        engine.ingest(pkt)
        time.sleep(0.1)

    hot_items = engine.filter_high_temps(50.0)
    engine.emit(
        LogLevel.DEBUG,
        f"Filtered {len(hot_items)} high-temperature alerts using lambda predicate.",
    )
    engine.emit(LogLevel.INFO, "Stream demo payload ready.")


if __name__ == "__main__":
    main()
