-- Satata Lab: editable starting reference intervals for common adult laboratory tests.
-- Additive and re-runnable. Does not alter results, invoices, or catalog rates.
-- These are general adult starting values, NOT a substitute for validating against the
-- centre's analyser/reagent insert and local population. Edit from Report Templates UI.
begin;

-- CBC: use sex-specific wording where applicable; report editor supports text ranges.
update public.lab_report_template_fields f
set reference_range = v.reference_range
from (values
 ('haemoglobin','Male 13.0–18.0; Female 12.0–16.0 g/dL'),
 ('rbc','Male 4.6–6.2; Female 4.2–5.4 ×10^12/L'),
 ('haematocrit','Male 40–55%; Female 36–48%'),
 ('mcv','80–100 fL'),
 ('mch','27–32 pg'),
 ('mchc','32–36 g/dL'),
 ('rdw_cv','11.5–14.5%'),
 ('total_wbc','4.0–11.0 ×10^9/L'),
 ('neutrophils','40–75%'),
 ('lymphocytes','20–45%'),
 ('monocytes','2–10%'),
 ('eosinophils','1–6%'),
 ('basophils','0–1%'),
 ('platelet_count','150–400 ×10^9/L'),
 ('mpv','7.5–12.0 fL'),
 ('pct','0.20–0.36%'),
 ('pdw','9–17 fL'),
 ('esr','Male 0–15; Female 0–20 mm/hr')
) v(field_key,reference_range)
where lower(f.field_key)=v.field_key
  and coalesce(trim(f.reference_range),'')='';

-- Common chemistry fields: update only blank reference ranges and only matching labels/keys.
update public.lab_report_template_fields f
set reference_range = v.reference_range
from (values
 ('fasting_glucose','70–99 mg/dL (3.9–5.5 mmol/L)'),
 ('fbs','70–99 mg/dL (3.9–5.5 mmol/L)'),
 ('rbs','Typically interpret against clinical context; lab-specific decision limits'),
 ('creatinine','Adult approx. 0.6–1.3 mg/dL; sex/method dependent'),
 ('alt','Approx. 4–36 U/L; method-dependent'),
 ('sgpt','Approx. 4–36 U/L; method-dependent'),
 ('ast','Approx. 8–33 U/L; method-dependent'),
 ('sgot','Approx. 8–33 U/L; method-dependent'),
 ('total_bilirubin','0.1–1.2 mg/dL'),
 ('bilirubin','0.1–1.2 mg/dL'),
 ('albumin','3.4–5.4 g/dL'),
 ('alkaline_phosphatase','Adults approx. 20–130 U/L; age-dependent'),
 ('sodium','135–145 mmol/L'),
 ('potassium','3.5–5.0 mmol/L'),
 ('chloride','96–106 mmol/L'),
 ('calcium','8.5–10.2 mg/dL'),
 ('urea','Approx. 15–40 mg/dL; method/unit dependent'),
 ('tsh','Approx. 0.4–4.0 mIU/L; assay/pregnancy dependent'),
 ('free_t4','Approx. 0.8–1.8 ng/dL; assay dependent'),
 ('ft4','Approx. 0.8–1.8 ng/dL; assay dependent'),
 ('total_cholesterol','Desirable <200 mg/dL'),
 ('triglyceride','Normal <150 mg/dL (fasting)'),
 ('hdl','Male >40; Female >50 mg/dL (general adult guide)'),
 ('ldl','Optimal <100 mg/dL (general adult guide)'),
 ('hba1c','Normal <5.7%; prediabetes 5.7–6.4%; diabetes ≥6.5% (diagnostic criteria)')
) v(field_key,reference_range)
where regexp_replace(lower(f.field_key),'[^a-z0-9_]','','g')=v.field_key
  and coalesce(trim(f.reference_range),'')='';

-- Qualitative assays should use the kit's stated negative/non-reactive cut-off;
-- do not fabricate assay-specific numerical cutoffs here.
commit;
