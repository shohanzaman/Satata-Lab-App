-- Satata Lab: seed the 100-test rate card supplied by the user.
-- Additive and re-runnable. Does not modify existing test codes or invoice history.
-- Prerequisites: base schema, 2026-10-13_test_group_subgroup_catalog.sql,
-- and the migration that creates lab_report_templates/lab_report_template_fields.
-- Safety: seed only active admin accounts; never seed every auth.users account.
begin;

insert into public.test_groups(user_id,name,code,display_order)
select u.id,v.name,v.code,v.ord
from public.user_profiles u cross join (values
('Haematology', 'HAEMATOLOGY', 10),
('Serology', 'SEROLOGY', 20),
('Urine & Stool', 'URINE_STOOL', 30),
('Microbiology', 'MICROBIOLOGY', 40),
('Biochemistry', 'BIOCHEMISTRY', 50),
('Immunology', 'IMMUNOLOGY', 60),
('Hormone', 'HORMONE', 70),
('Invoice-only', 'INVOICE_ONLY', 80),
('Cytology & Histopathology', 'CYTOLOGY_HISTOPATHOLOGY', 90)
) v(name,code,ord)
where u.role = 'admin' and u.active = true
on conflict (user_id,name) do nothing;

insert into public.test_subgroups(user_id,group_id,name,code,display_order)
select g.user_id,g.id,v.sub_name,upper(regexp_replace(v.sub_name,'[^A-Za-z0-9]+','_','g')),v.ord
from public.test_groups g join (values
('Haematology', 'Complete Blood Count', 10),
('Haematology', 'Peripheral Blood Film', 20),
('Haematology', 'Haematology Profile', 30),
('Haematology', 'Haemoglobin', 40),
('Haematology', 'ESR', 50),
('Haematology', 'Eosinophil Count', 60),
('Serology', 'Rapid Infectious Disease Tests', 70),
('Haematology', 'Coagulation', 80),
('Urine & Stool', 'Urine Routine Examination', 90),
('Microbiology', 'Culture & Sensitivity', 100),
('Haematology', 'Blood Group & Typing', 110),
('Urine & Stool', 'Urine Chemistry', 120),
('Urine & Stool', 'Stool Routine Examination', 130),
('Microbiology', 'Microscopy', 140),
('Biochemistry', 'Diabetes & Glycaemic Profile', 150),
('Biochemistry', 'Renal Profile', 160),
('Biochemistry', 'Liver Function Tests', 170),
('Biochemistry', 'Enzymes & Cardiac Markers', 180),
('Biochemistry', 'Lipid Profile', 190),
('Biochemistry', 'Electrolytes', 200),
('Biochemistry', 'Mineral & Bone Profile', 210),
('Immunology', 'Iron & Nutritional Markers', 220),
('Biochemistry', 'Coagulation', 230),
('Immunology', 'Autoimmune Tests', 240),
('Hormone', 'Reproductive Hormones', 250),
('Hormone', 'Adrenal & Pituitary Hormones', 260),
('Serology', 'Serology & Immunology', 270),
('Immunology', 'Inflammatory Markers', 280),
('Serology', 'Toxicology & Drug Screening', 290),
('Serology', 'Hepatitis Tests', 300),
('Serology', 'HIV Tests', 310),
('Serology', 'Dengue Tests', 320),
('Hormone', 'Thyroid Profile', 330),
('Hormone', 'Tumour Markers', 340),
('Immunology', 'Allergy & Immunology', 350),
('Immunology', 'Tumour Markers', 360),
('Haematology', 'Haemoglobin Studies', 370),
('Serology', 'H. Pylori Tests', 380),
('Biochemistry', 'Vitamins & Nutrition', 390),
('Invoice-only', 'ECG', 400),
('Cytology & Histopathology', 'Cytology', 410),
('Biochemistry', 'Iron & Nutritional Markers', 420),
('Cytology & Histopathology', 'Histopathology', 430)
) v(group_name,sub_name,ord) on g.name=v.group_name
where g.user_id in (select id from public.user_profiles where role = 'admin' and active = true)
on conflict (group_id,name) do nothing;

with data as (select * from (values
('01', 'CBC (C.C)', 'Haematology', 'Complete Blood Count', 400, 'blood'),
('02', 'PBF', 'Haematology', 'Peripheral Blood Film', 500, 'blood'),
('03', 'TC, DC, Hb% ESR', 'Haematology', 'Haematology Profile', 300, 'blood'),
('04', 'Hb% (Haemoglobin)', 'Haematology', 'Haemoglobin', 150, 'blood'),
('05', 'ESR', 'Haematology', 'ESR', 100, 'blood'),
('06', 'TCE', 'Haematology', 'Eosinophil Count', 150, 'blood'),
('07', 'Malaria ICT', 'Serology', 'Rapid Infectious Disease Tests', 300, 'serology'),
('08', 'BT, CT', 'Haematology', 'Coagulation', 200, 'blood'),
('09', 'Urine R/E', 'Urine & Stool', 'Urine Routine Examination', 150, 'urine'),
('10', 'Pregnancy Test', 'Serology', 'Rapid Infectious Disease Tests', 100, 'serology'),
('11', 'Urine for C/S', 'Microbiology', 'Culture & Sensitivity', 700, 'microbiology'),
('12', 'Blood Grouping', 'Haematology', 'Blood Group & Typing', 150, 'blood'),
('13', 'ACR', 'Urine & Stool', 'Urine Chemistry', 1300, 'urine'),
('14', 'Stool for R/E', 'Urine & Stool', 'Stool Routine Examination', 300, 'stool'),
('15', 'Occult Blood Test (OBT)', 'Urine & Stool', 'Stool Routine Examination', 300, 'stool'),
('16', 'Reducing Substance', 'Urine & Stool', 'Urine Chemistry', 70, 'urine'),
('17', 'Sputum for AFB', 'Microbiology', 'Microscopy', 300, 'microbiology'),
('18', 'Semen Analysis', 'Microbiology', 'Microscopy', 550, 'microbiology'),
('19', 'H. Bacillus', 'Microbiology', 'Microscopy', 350, 'microbiology'),
('20', 'Montoux Test (MT)', 'Serology', 'Rapid Infectious Disease Tests', 350, 'serology'),
('21', 'HbA1c', 'Biochemistry', 'Diabetes & Glycaemic Profile', 1200, 'biochemistry'),
('22', 'FBS / 2hr AGD (75gm)', 'Biochemistry', 'Diabetes & Glycaemic Profile', 150, 'biochemistry'),
('23', 'RBS', 'Biochemistry', 'Diabetes & Glycaemic Profile', 150, 'biochemistry'),
('24', 'CUS', 'Biochemistry', 'Renal Profile', 100, 'biochemistry'),
('25', 'S. Bilirubin', 'Biochemistry', 'Liver Function Tests', 300, 'biochemistry'),
('26', 'SGPT / SGOT', 'Biochemistry', 'Liver Function Tests', 400, 'biochemistry'),
('27', 'S. Alkaline Phosphatase', 'Biochemistry', 'Liver Function Tests', 650, 'biochemistry'),
('28', 'S. Amylase', 'Biochemistry', 'Enzymes & Cardiac Markers', 650, 'biochemistry'),
('29', 'S. LDH', 'Biochemistry', 'Enzymes & Cardiac Markers', 300, 'biochemistry'),
('30', 'CKMB', 'Biochemistry', 'Enzymes & Cardiac Markers', 800, 'biochemistry'),
('31', 'S. Troponin-I (cTnI)', 'Biochemistry', 'Enzymes & Cardiac Markers', 1300, 'biochemistry'),
('32', 'Lipid Profile', 'Biochemistry', 'Lipid Profile', 1000, 'biochemistry'),
('33', 'S. Cholesterol', 'Biochemistry', 'Lipid Profile', 300, 'biochemistry'),
('34', 'TG (S. Triglyceride)', 'Biochemistry', 'Lipid Profile', 300, 'biochemistry'),
('35', 'S. Urea', 'Biochemistry', 'Renal Profile', 500, 'biochemistry'),
('36', 'S. Creatinine', 'Biochemistry', 'Renal Profile', 400, 'biochemistry'),
('37', 'S. Electrolyte', 'Biochemistry', 'Electrolytes', 800, 'biochemistry'),
('38', 'S. Calcium', 'Biochemistry', 'Mineral & Bone Profile', 400, 'biochemistry'),
('39', 'S. Uric Acid', 'Biochemistry', 'Renal Profile', 400, 'biochemistry'),
('40', 'S. Albumin', 'Biochemistry', 'Liver Function Tests', 400, 'biochemistry'),
('41', 'S. Ferritin', 'Immunology', 'Iron & Nutritional Markers', 1200, 'immunology'),
('42', 'D. Dimer', 'Biochemistry', 'Coagulation', 1800, 'biochemistry'),
('43', 'ANA', 'Immunology', 'Autoimmune Tests', 1200, 'immunology'),
('44', 'CPK', 'Biochemistry', 'Enzymes & Cardiac Markers', 1200, 'biochemistry'),
('45', 'LH', 'Hormone', 'Reproductive Hormones', 1200, 'hormone'),
('46', 'S. Magnesium', 'Biochemistry', 'Electrolytes', 1200, 'biochemistry'),
('47', 'Anti CCP', 'Immunology', 'Autoimmune Tests', 1800, 'immunology'),
('48', 'S. Cortisol Level', 'Hormone', 'Adrenal & Pituitary Hormones', 1200, 'hormone'),
('49', 'ASO Titre', 'Serology', 'Serology & Immunology', 400, 'serology'),
('50', 'CRP (QT)', 'Immunology', 'Inflammatory Markers', 400, 'immunology'),
('51', 'VDRL', 'Serology', 'Serology & Immunology', 400, 'serology'),
('52', 'TPHA (ICT)', 'Serology', 'Serology & Immunology', 400, 'serology'),
('53', 'R.A Test (Qual)', 'Immunology', 'Autoimmune Tests', 400, 'immunology'),
('54', 'Dope Test', 'Serology', 'Toxicology & Drug Screening', 1350, 'serology'),
('55', 'HBs Ag (ELISA)', 'Serology', 'Hepatitis Tests', 1200, 'serology'),
('56', 'HBs Ag ICT', 'Serology', 'Hepatitis Tests', 300, 'serology'),
('57-ICT', 'HCV ICT', 'Serology', 'Hepatitis Tests', 400, 'serology'),
('57-ELISA', 'HCV ELISA', 'Serology', 'Hepatitis Tests', 1200, 'serology'),
('58-ICT', 'Anti HCV ICT', 'Serology', 'Hepatitis Tests', 600, 'serology'),
('58-ELISA', 'Anti HCV ELISA', 'Serology', 'Hepatitis Tests', 1400, 'serology'),
('59', 'HIV ICT', 'Serology', 'HIV Tests', 600, 'serology'),
('60', 'HIV 1 & 2', 'Serology', 'HIV Tests', 1200, 'serology'),
('61', 'ICT Dengue NS1 (Govt. Rate)', 'Serology', 'Dengue Tests', 300, 'serology'),
('62', 'ICT Dengue IgG/IgM (Govt. Rate)', 'Serology', 'Dengue Tests', 300, 'serology'),
('63', 'B. HCG', 'Hormone', 'Reproductive Hormones', 1200, 'hormone'),
('64', 'Prothrombin Time', 'Haematology', 'Coagulation', 800, 'blood'),
('65', 'Filaria Test (ICT)', 'Serology', 'Rapid Infectious Disease Tests', 800, 'serology'),
('66', 'Widal Test', 'Serology', 'Serology & Immunology', 400, 'serology'),
('67', 'Weil Felix Reaction', 'Serology', 'Serology & Immunology', 600, 'serology'),
('68', 'Chikungunya (ICT)', 'Serology', 'Rapid Infectious Disease Tests', 800, 'serology'),
('69', 'ICT.T.B (Hexagon)', 'Serology', 'Rapid Infectious Disease Tests', 500, 'serology'),
('70', 'T3, T4, TSH', 'Hormone', 'Thyroid Profile', 2300, 'hormone'),
('71', 'TSH', 'Hormone', 'Thyroid Profile', 800, 'hormone'),
('72', 'FT3 / FT4', 'Hormone', 'Thyroid Profile', 1300, 'hormone'),
('73', 'Prolactin', 'Hormone', 'Reproductive Hormones', 1400, 'hormone'),
('74', 'Testosterone', 'Hormone', 'Reproductive Hormones', 1300, 'hormone'),
('75', 'Estrogen', 'Hormone', 'Reproductive Hormones', 1200, 'hormone'),
('76', 'Progesterone', 'Hormone', 'Reproductive Hormones', 1300, 'hormone'),
('77', 'Estradiol', 'Hormone', 'Reproductive Hormones', 1200, 'hormone'),
('78', 'FSH', 'Hormone', 'Reproductive Hormones', 1300, 'hormone'),
('79', 'PSA (Con)', 'Hormone', 'Tumour Markers', 1200, 'hormone'),
('80', 'S. IgE', 'Immunology', 'Allergy & Immunology', 1200, 'immunology'),
('81', 'S. CA-125', 'Immunology', 'Tumour Markers', 1300, 'immunology'),
('82', 'Aldehyde Test', 'Serology', 'Serology & Immunology', 400, 'serology'),
('83', 'Hb Electrophoresis', 'Haematology', 'Haemoglobin Studies', 1800, 'blood'),
('84-ICT', 'Anti H. pylori IgG ICT', 'Serology', 'H. Pylori Tests', 1200, 'serology'),
('84-ELISA', 'Anti H. pylori IgG ELISA', 'Serology', 'H. Pylori Tests', 2000, 'serology'),
('85-ICT', 'Anti H. pylori IgM ICT', 'Serology', 'H. Pylori Tests', 1200, 'serology'),
('85-ELISA', 'Anti H. pylori IgM ELISA', 'Serology', 'H. Pylori Tests', 2000, 'serology'),
('86', 'Pus for C/S', 'Microbiology', 'Culture & Sensitivity', 1000, 'microbiology'),
('87', 'Blood for C/S', 'Microbiology', 'Culture & Sensitivity', 1500, 'microbiology'),
('88', 'Vitamin B-12', 'Biochemistry', 'Vitamins & Nutrition', 3500, 'biochemistry'),
('89', 'Vitamin D3 Level', 'Biochemistry', 'Vitamins & Nutrition', 3500, 'biochemistry'),
('90', 'Vitamin D', 'Biochemistry', 'Vitamins & Nutrition', 3500, 'biochemistry'),
('91', 'HLA-B27', 'Immunology', 'Autoimmune Tests', 3500, 'immunology'),
('92', 'ECG', 'Invoice-only', 'ECG', 250, 'ecg_invoice'),
('93', 'FNAC', 'Cytology & Histopathology', 'Cytology', 1600, 'cytology'),
('94', 'Platelet Count', 'Haematology', 'Complete Blood Count', 200, 'blood'),
('95', 'S. Iron', 'Biochemistry', 'Iron & Nutritional Markers', 1200, 'biochemistry'),
('96', 'Urine Albumin', 'Urine & Stool', 'Urine Chemistry', 450, 'urine'),
('97', 'Febrile Antigen', 'Serology', 'Serology & Immunology', 1200, 'serology'),
('98', 'Triple Antigen', 'Serology', 'Serology & Immunology', 1200, 'serology'),
('99', 'Breast Lump', 'Cytology & Histopathology', 'Histopathology', 3000, 'histopathology'),
('100', 'Morning Cortisol', 'Hormone', 'Adrenal & Pituitary Hormones', 1200, 'hormone')
) v(code,name,group_name,subgroup_name,price,department))
insert into public.test_catalog(user_id,code,name,category,price,service_type,department,active,specimen,group_id,subgroup_id,report_enabled,inventory_tracked)
select u.id,d.code,d.name,d.group_name,d.price,
case when d.department='ecg_invoice' then 'invoice_only' else 'lab_test' end,
d.department,true,
case when d.department='urine' then 'Urine' when d.department='stool' then 'Stool' when d.department='microbiology' then 'As specified' when d.department='cytology' or d.department='histopathology' then 'Tissue / aspirate' else 'Blood' end,
g.id,s.id,d.department <> 'ecg_invoice',false
from public.user_profiles u cross join data d
join public.test_groups g on g.user_id=u.id and g.name=d.group_name
join public.test_subgroups s on s.user_id=u.id and s.group_id=g.id and s.name=d.subgroup_name
where u.role = 'admin' and u.active = true
  and not exists(select 1 from public.test_catalog old where old.user_id=u.id and old.code=d.code);

-- Create a usable starter report template for each seeded laboratory test.
-- The result field is intentionally generic; test-specific structured parameters can be added by an administrator.
insert into public.lab_report_templates(user_id,test_id,title,department,active)
select tc.user_id,tc.id,tc.name,tc.department,true
from public.test_catalog tc
where (tc.code in ('01','02','03','04','05','06','07','08','09','10','11','12','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31','32','33','34','35','36','37','38','39','40','41','42','43','44','45','46','47','48','49','50','51','52','53','54','55','56','57','58','59','60','61','62','63','64','65','66','67','68','69','70','71','72','73','74','75','76','77','78','79','80','81','82','83','84','85','86','87','88','89','90','91','93','94','95','96','97','98','99','100') or tc.code in ('57-ICT','57-ELISA','58-ICT','58-ELISA','84-ICT','84-ELISA','85-ICT','85-ELISA'))
and tc.user_id in (select id from public.user_profiles where role = 'admin' and active = true)
  and not exists(select 1 from public.lab_report_templates rt where rt.user_id=tc.user_id and rt.test_id=tc.id);

with field_seed(test_code,field_key,label,unit,display_order) as (values
  ('01','hb','Haemoglobin','g/dL',1),('01','rbc','RBC Count','million/µL',2),('01','hct','Haematocrit','%',3),('01','mcv','MCV','fL',4),('01','mch','MCH','pg',5),('01','mchc','MCHC','g/dL',6),('01','wbc','Total WBC Count','/µL',7),('01','neutrophils','Neutrophils','%',8),('01','lymphocytes','Lymphocytes','%',9),('01','monocytes','Monocytes','%',10),('01','eosinophils','Eosinophils','%',11),('01','basophils','Basophils','%',12),('01','platelets','Platelet Count','/µL',13),
  ('09','colour','Colour','',1),('09','appearance','Appearance','',2),('09','specific_gravity','Specific Gravity','',3),('09','ph','pH','',4),('09','protein','Protein','',5),('09','glucose','Glucose','',6),('09','ketone','Ketone','',7),('09','rbc_urine','RBC / HPF','/HPF',8),('09','pus_cells','Pus Cells','/HPF',9),('09','epithelial_cells','Epithelial Cells','/HPF',10),('09','casts','Casts','',11),('09','crystals','Crystals','',12),
  ('32','total_cholesterol','Total Cholesterol','mg/dL',1),('32','triglycerides','Triglycerides','mg/dL',2),('32','hdl','HDL Cholesterol','mg/dL',3),('32','ldl','LDL Cholesterol','mg/dL',4),('32','vldl','VLDL Cholesterol','mg/dL',5),
  ('26','sgpt','SGPT / ALT','U/L',1),('26','sgot','SGOT / AST','U/L',2),
  ('70','t3','T3','ng/mL',1),('70','t4','T4','µg/dL',2),('70','tsh','TSH','µIU/mL',3),
  ('72','ft3','FT3','pg/mL',1),('72','ft4','FT4','ng/dL',2),
  ('37','sodium','Sodium','mmol/L',1),('37','potassium','Potassium','mmol/L',2),('37','chloride','Chloride','mmol/L',3),('37','bicarbonate','Bicarbonate','mmol/L',4),
  ('22','fasting_glucose','Fasting Glucose','mg/dL',1),('22','2hr_glucose','2-hour Glucose','mg/dL',2),
  ('03','tc','Total Count','/µL',1),('03','dc','Differential Count','%',2),('03','hb3','Haemoglobin','g/dL',3),('03','esr','ESR','mm/hr',4),
  ('08','bt','Bleeding Time','min',1),('08','ct','Clotting Time','min',2),
  ('64','pt','Prothrombin Time','seconds',1),('64','inr','INR','',2),
  ('12','abo','ABO Group','',1),('12','rh','Rh Type','',2)
)
insert into public.lab_report_template_fields(template_id,field_key,label,unit,reference_range,display_order)
select rt.id,coalesce(fs.field_key,'result'),coalesce(fs.label,'Result'),fs.unit,null,coalesce(fs.display_order,1)
from public.lab_report_templates rt
join public.test_catalog tc on tc.id=rt.test_id and tc.user_id=rt.user_id
left join field_seed fs on fs.test_code=tc.code
where (tc.code in ('01','02','03','04','05','06','07','08','09','10','11','12','13','14','15','16','17','18','19','20','21','22','23','24','25','26','27','28','29','30','31','32','33','34','35','36','37','38','39','40','41','42','43','44','45','46','47','48','49','50','51','52','53','54','55','56','57','58','59','60','61','62','63','64','65','66','67','68','69','70','71','72','73','74','75','76','77','78','79','80','81','82','83','84','85','86','87','88','89','90','91','93','94','95','96','97','98','99','100') or tc.code in ('57-ICT','57-ELISA','58-ICT','58-ELISA','84-ICT','84-ELISA','85-ICT','85-ELISA'))
and tc.user_id in (select id from public.user_profiles where role = 'admin' and active = true)
  and not exists(select 1 from public.lab_report_template_fields f where f.template_id=rt.id);


commit;
