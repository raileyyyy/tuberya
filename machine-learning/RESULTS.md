# Machine Learning — Pipe Leak Detection Results

**Branch**: `machine-learning`  
**Dataset**: `machine-learning/dataset/location_aware_gis_leakage_dataset.csv`  
**Samples**: 5,000  
**Leak Rate**: 6.46% (323 leaks / 4,677 normal)

---

## Model: Random Forest Classifier
- **Accuracy**: 100.00% (test set, n=1000)
- **Leak Recall**: 100.00% — detects all leaks (0 missed)
- **Leak Precision**: 100.00% — zero false alarms
- **AUC-ROC**: 1.0000
- **Cross-Validated Accuracy** (5-fold): 99.94% (only 3 leaks missed across 5000 samples)

---

## Top Features (Leak Indicators)

| Feature | Correlation / Importance | Interpretation |
|---|---|---|
| **Flow_Rate** | +0.33 / 48.6% | Higher flow = leak likely |
| **Pressure** | -0.33 / 47.0% | Lower pressure = leak likely |
| Temperature | -0.02 / 0.8% | Minor signal |
| Longitude | -0.01 / 0.7% | Geographic context |
| RPM / Operational_Hours | ~0 / ~0.5% | Machinery state (low predictive) |

**Key insight**: Leak detection is almost entirely driven by the **Pressure ↔ Flow_Rate** inverse relationship. When a pipe leaks, pressure drops and flow rate increases. The model captures this physical signature with near-perfect accuracy.

---

## Confusion Matrix (Test Set)

|                    | Pred: No Leak | Pred: Leak |
|--------------------|--------------:|-----------:|
| **Actual: No Leak** | 935 | 0 |
| **Actual: Leak**    | 0 | 65 |

---

## Files Created

- `machine-learning/leak_detection_model.py` — training & evaluation script
- `machine-learning/leak_detection_model.pkl` — saved Random Forest model
- `machine-learning/RESULTS.md` — this summary

---

## Recommendations for Deployment

1. **Threshold tuning**: Even at 100% on this dataset, deploy with a conservative probability threshold to avoid false positives in production noise.
2. **Real-time monitoring**: Use Pressure + Flow_Rate as primary sensors (they account for ~96% of model importance).
3. **Geographic validation**: Validate on unseen Zone/Block combinations to confirm generalization.
4. **Class imbalance handling**: With 6.46% leak rate, always use `class_weight='balanced'` or SMOTE in future iterations.

---

*Generated: 2026-10-31 on branch `machine-learning`*
