/** Builds frames in the exact shape tuberya_final.ino's buildPayload writes. */

export interface FrameOptions {
  flowInLpm?: number;
  flowOutLpm?: number;
  pressurePsi?: number;
  pressureAvailable?: boolean;
  /** Vibration RMS; null marks the MPU6050 unavailable. */
  vibrationA?: number | null;
  vibrationB?: number | null;
  timestamp?: number;
  uptimeMs?: number;
}

/** 2026-10-23 02:00 in Manila (UTC+8): inside the default inactive hours. */
export const NIGHT = Date.UTC(2026, 9, 22, 18, 0);
/** 2026-10-23 14:00 in Manila: outside inactive hours. */
export const DAY = Date.UTC(2026, 9, 23, 6, 0);

export function frame(o: FrameOptions = {}): Record<string, unknown> {
  const vibration = (rms: number | null | undefined) =>
    rms === null
      ? { available: false }
      : {
          available: true,
          ax_m_s2: -0.3,
          ay_m_s2: 0.1,
          az_m_s2: 9.9,
          rms_m_s2: rms ?? 0.05,
          peak_m_s2: (rms ?? 0.05) * 3,
          sample_count: 250,
        };
  const pressurePsi = o.pressurePsi ?? 70;
  return {
    device: { online: true, uptime_ms: o.uptimeMs ?? 125000, wifi_connected: true },
    flow_in: { flow_rate_lpm: o.flowInLpm ?? 0, total_liters: 13.1 },
    flow_out: { flow_rate_lpm: o.flowOutLpm ?? 0, total_liters: 12.7 },
    pressure: {
      available: o.pressureAvailable ?? true,
      pressure_kpa: pressurePsi / 0.1450377,
      pressure_bar: pressurePsi / 14.50377,
      pressure_psi: pressurePsi,
    },
    vibration_a: vibration(o.vibrationA),
    vibration_b: vibration(o.vibrationB),
    sensor_health: {
      pressure: o.pressureAvailable ?? true,
      flow_in: true,
      flow_out: true,
      mpu6050_a: o.vibrationA !== null,
      mpu6050_b: o.vibrationB !== null,
    },
    timestamp: o.timestamp ?? DAY,
  };
}
