-- إصلاح أسماء المواسم القديمة التي كانت تعرض «1448-جمادى الآخرة» (اسم الشهر والرقم مكررين).
-- المفتاح القديم كان YYYY-<اسم الشهر>؛ نجعله <اسم الشهر> YYYY مثل بقية المواسم.
update public.seasons
set label = split_part(key, '-', 2) || ' ' || split_part(key, '-', 1),
    updated_at = now()
where key ~ '^[0-9]{4}-[^0-9]+$'
  and label = key;

-- المفاتيح الرقمية (YYYY-N) تُعرض كذلك حتى تزامنها الواجهة؛ نضبطها هنا أيضًا.
update public.seasons
set label = case split_part(key, '-', 2)
    when '1' then 'محرم' when '2' then 'صفر' when '3' then 'ربيع الأول'
    when '4' then 'ربيع الآخر' when '5' then 'جمادى الأولى'
    when '6' then 'جمادى الآخرة' when '7' then 'رجب' when '8' then 'شعبان'
    when '9' then 'رمضان' when '10' then 'شوال' when '11' then 'ذو القعدة'
    when '12' then 'ذو الحجة' else split_part(key, '-', 2) end
  || ' ' || split_part(key, '-', 1),
    updated_at = now()
where key ~ '^[0-9]{4}-[0-9]{1,2}$'
  and label = key;
