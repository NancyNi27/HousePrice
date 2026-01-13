# OMEXOM – NZ House Price Market Analysis

> **Tech Stack**: SQL Server (Medallion Layers) + Power BI + DAX

> **Dashboard**: https://app.powerbi.com/groups/me/reports/733611ff-12d6-40b0-b613-72c07019aa6a/408364e8181c243ead8c?experience=power-bi

---

## What I Built

A Power BI dashboard analyzing NZ house price trends to answer:
**What drives price growth? Which segments contribute most? Which features deliver the strongest value & margin impact?**

**Key Components**:

* SQL medallion pipeline (**Bronze → Silver → Gold**)
* Star-schema ready curated tables (Gold layer)
* Key DAX analytics:

  * **Average Price Bridge** (baseline → YoY changes → actual)
  * **Relative YoY Growth Contribution** (by bedroom type)
  * **Feature Driver Matrix** (Impact / Premium / Prevalence / Tier)
  * **Margin simulation using a What-if parameter**
* Single-page dashboard combining:

  * growth decomposition + driver diagnostics + profitability view

![Dashboard Overall View](images/overview.png)

---

## Quick Findings

**2025 Snapshot (Dashboard view)**:

* Market average price increased steadily from 2023 baseline to 2025 actual
* **Bedroom mix is not equally contributing**:

  * some bedroom types outperform market avg change (positive relative contribution)
  * others underperform and drag total performance
* **Mainroad is a Top Driver**:

  * high prevalence + strong premium + high overall impact
* **Furnishing has clear commercial leverage**:

  * furnished houses show higher avg price
  * margin per property increases significantly under realistic gross margin assumptions

**What This Means**:
Price growth is not just “market went up”. The dashboard isolates:

* **which segment created the incremental growth**
* **which features deliver scalable impact**
* **where profitability changes if we shift feature strategy**

---

## The Data Story

### 1. Market Price Growth Over Time (Price Bridge)

The **Average Price Bridge (NZD $K)** shows how the market moved across:

* 2023 Baseline
* 2023→2024 Change
* 2024→2025 Change
* 2025 Actual

This makes the trend explainable and executive-friendly compared with line charts.

![Price Bridge](images/price_bridge.png)

---

### 2. Bedroom Segments – Relative YoY Growth Contribution

Instead of only showing raw price change per bedroom, I built a **relative contribution model**:

> **Relative Contribution**
> = (Bedroom Price Change − Market Avg Change) × Bedroom Weight

Where:

* Bedroom Price Change = AvgPrice2025(bedrooms) − AvgPrice2024(bedrooms)
* Market Avg Change = AvgPrice2025(all) − AvgPrice2024(all)
* Bedroom Weight = share of properties in that bedroom type

This answers a critical question:

> Are bedrooms performing well **because the market rose**,
> or because they **outperformed the market**?

![Bedroom Contribution](images/bedroom_relative_contribution.png)

---

### 3. Furnishing Premium & Margin (Commercial Lever)

**Furnishing status** (Unfurnished / Semi-Furnished / Furnished)

A combo chart highlights:

* **Bars:** Avg price by furnishing
* **Line:** Margin per property (gross margin rate adjustable via parameter)

This tells a clear business story:

> Furnishing is a controllable “finishing strategy” that can raise both price and margin.

![Furnishing Premium & Margin](images/furnishing_combo.png)

---

### 4. Feature Driver Matrix (Impact, Premium, Prevalence, Tier + Margin)

A consolidated matrix ranks key features by:

| Metric                    | Definition                       |
| ------------------------- | -------------------------------- |
| **Impact ($K)**           | estimated contribution magnitude |
| **Premium %**             | uplift vs feature absent         |
| **Prevalence %**          | how common the feature is        |
| **Driver Tier**           | importance classification        |
| **Estimated Margin ($K)** | Impact × Gross Margin Rate       |

Features are grouped into 4 business categories:

* **Location:** Mainroad, PrefArea
* **Structure:** Parking, Basement
* **Comfort:** AC, HotWater, Guestroom
* **Finishing:** Furnished

Driver Tier is visually styled using conditional background color formatting.

![Feature Matrix](images/feature_driver_matrix.png)

---

## How I Built It

### SQL ETL Pipeline (Medallion Architecture)

```
Bronze (Raw ingest)
   → Silver (Cleaned + standardized + time-series)
   → Gold (Dim + Fact, reporting ready)
   → Power BI semantic layer
```

**Design intent**:

* Bronze = raw landing
* Silver = clean modelling layer
* Gold = star schema / BI layer

---

### Star Schema (Gold Layer)

Core modelling follows a BI-friendly pattern:

```
Gold DimDate
Gold DimHouse
Gold FactAverageHousePrice
```

---

## Key Measures (DAX)

### 1) Relative YoY Growth Contribution ($K)

A market-adjusted contribution logic:

```dax
Relative Contribution ($K) =
VAR b = SELECTEDVALUE('Silver HousePriceTimeSeries'[bedrooms])

-- Avg price change by bedroom (2025 vs 2024)
VAR Price2025 =
    CALCULATE(
        AVERAGE('Silver HousePriceTimeSeries'[price]),
        'Silver HousePriceTimeSeries'[Year] = 2025,
        'Silver HousePriceTimeSeries'[bedrooms] = b
    )
VAR Price2024 =
    CALCULATE(
        AVERAGE('Silver HousePriceTimeSeries'[price]),
        'Silver HousePriceTimeSeries'[Year] = 2024,
        'Silver HousePriceTimeSeries'[bedrooms] = b
    )
VAR PriceChange = Price2025 - Price2024

-- Bedroom weight (market share)
VAR w = [Bedroom Weight %]

-- Market-level avg price change (remove bedroom filters)
VAR MarketPrice2025 =
    CALCULATE(
        AVERAGE('Silver HousePriceTimeSeries'[price]),
        'Silver HousePriceTimeSeries'[Year] = 2025,
        REMOVEFILTERS('Silver HousePriceTimeSeries'[bedrooms])
    )
VAR MarketPrice2024 =
    CALCULATE(
        AVERAGE('Silver HousePriceTimeSeries'[price]),
        'Silver HousePriceTimeSeries'[Year] = 2024,
        REMOVEFILTERS('Silver HousePriceTimeSeries'[bedrooms])
    )
VAR MarketAvgChange = MarketPrice2025 - MarketPrice2024

-- Relative contribution
VAR Relative = (PriceChange - MarketAvgChange) * w

RETURN DIVIDE(Relative, 1000)
```

---

### 2) Margin Simulation (What-if Parameter)

Gross Margin Rate is controlled through a parameter and used for margin impact:

```dax
Estimated Margin Impact ($K) =
VAR gm = [Gross Margin Rate Value]
RETURN
[Feature Impact ($K)] * gm
```

---

## Caveats

**What I’m assuming**:

* property count-based market share reflects market mix
* the margin parameter represents average gross margin (not feature-specific cost)

---
## Next Steps

If extending this report:

1. Integrate listing lifecycle dataset to enable **Days on Market** analysis
2. Add feature cost inputs to compute **net margin uplift**
3. Expand segmentation:

   * region / suburb tier
   * price bracket groups
4. Automate pipeline refresh (ADF / Fabric / Databricks)

---

## Files

```
NZ-HOUSE-PRICE-MARKET-ANALYSIS/
├── README.md
├── sql/
│   ├── 00_create_db.sql
│   ├── 01_bronze_create_table.sql
│   ├── 02_bronze_validation.sql
│   ├── 03_silver_layer.sql
│   ├── 04_data_quality_rules.sql
│   ├── 05_audit_quality_issues.sql
│   ├── 06_failed_silver_records_audit.sql
│   └── 07_gold_layer_star_schema.sql
├── powerbi/
│   ├── properties_final.pbix
│   
├── images/
   ├── overview.png
   ├── price_bridge.png
   ├── bedroom_relative_contribution.png
   ├── furnishing_combo.png
   └── feature_driver_matrix.png

```

