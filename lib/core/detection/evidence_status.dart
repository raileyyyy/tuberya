/// How one piece of evidence turned out for one reading.
enum EvidenceStatus {
  /// Abnormal evidence observed.
  present,

  /// Evaluated and within normal limits.
  absent,

  /// Could not be evaluated.
  unavailable,

  /// Evaluated, but the readings contradict each other (outlet exceeds
  /// inlet). Treated as unavailable for classification.
  inconsistent,

  /// Evaluated, but the reading has more than one explanation (an outlet
  /// reading zero while the inlet flows; pressure at the transmitter's
  /// clamp floor). Reported, never used to confirm a leak.
  ambiguous,
}

extension EvidenceStatusLabel on EvidenceStatus {
  String get label => switch (this) {
    EvidenceStatus.present => 'present',
    EvidenceStatus.absent => 'absent',
    EvidenceStatus.unavailable => 'unavailable',
    EvidenceStatus.inconsistent => 'inconsistent',
    EvidenceStatus.ambiguous => 'ambiguous',
  };

  bool get isEvaluated =>
      this == EvidenceStatus.present || this == EvidenceStatus.absent;
}
