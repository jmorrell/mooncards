///|
pub(all) enum SqlParam {
  Null
  Str(String)
  Int(Int32)
  Int64(Int64)
  Float(Double)
}

///|
pub(all) struct SqlRunResult {
  last_row_id : Int32
  changes : Int32
}

///|
fn sql_params_to_js(params : Array[SqlParam]) -> JsVal {
  let arr = js_arr_new()
  for param in params {
    match param {
      Null => js_arr_push(arr, js_null())
      Str(s) => js_arr_push(arr, js_str_val(s))
      Int(i) => js_arr_push(arr, js_int_val(i))
      Int64(i) => js_arr_push(arr, js_number_val(i.to_double()))
      Float(d) => js_arr_push(arr, js_number_val(d))
    }
  }
  arr
}

///|
extern "js" fn sql_exec_raw(sql : SqlHandle, script : String) -> Unit =
  #| (sql, script) => { sql.exec(script); }

///|
pub fn sql_exec(sql : SqlHandle, script : String) -> Unit {
  sql_exec_raw(sql, script)
}

///|
extern "js" fn sql_all_json_raw(
  sql : SqlHandle,
  query : String,
  params : JsVal,
) -> String =
  #| (sql, query, params) => {
  #|   const res = sql.exec(query, ...params);
  #|   let rows;
  #|   if (res && typeof res.toArray === 'function') {
  #|     rows = res.toArray();
  #|   } else if (Array.isArray(res)) {
  #|     rows = res;
  #|   } else {
  #|     rows = [];
  #|   }
  #|   return JSON.stringify(rows, (_, value) =>
  #|     typeof value === 'bigint' ? Number(value) : value
  #|   );
  #| }

///|
extern "js" fn sql_first_json_raw(
  sql : SqlHandle,
  query : String,
  params : JsVal,
) -> String =
  #| (sql, query, params) => {
  #|   const res = sql.exec(query, ...params);
  #|   let rows;
  #|   if (res && typeof res.toArray === 'function') {
  #|     rows = res.toArray();
  #|   } else if (Array.isArray(res)) {
  #|     rows = res;
  #|   } else {
  #|     rows = [];
  #|   }
  #|   if (!rows || rows.length === 0) return 'null';
  #|   return JSON.stringify(rows[0], (_, value) =>
  #|     typeof value === 'bigint' ? Number(value) : value
  #|   );
  #| }

///|
extern "js" fn sql_run_raw(
  sql : SqlHandle,
  query : String,
  params : JsVal,
) -> JsVal =
  #| (sql, query, params) => {
  #|   const scalar = (q) => {
  #|     try {
  #|       const r = sql.exec(q);
  #|       if (r && typeof r.toArray === 'function') {
  #|         const rows = r.toArray();
  #|         if (rows && rows.length > 0) {
  #|           for (const key in rows[0]) return Number(rows[0][key]);
  #|         }
  #|       } else if (r && typeof r.one === 'function') {
  #|         const row = r.one();
  #|         if (row) {
  #|           for (const key in row) return Number(row[key]);
  #|         }
  #|       }
  #|     } catch (_) {}
  #|     return 0;
  #|   };
  #|   const res = sql.exec(query, ...params);
  #|   let changes = 0;
  #|   let lastId = 0;
  #|   if (res != null) {
  #|     if (typeof res.toArray === 'function') {
  #|       try { res.toArray(); } catch (_) {}
  #|     }
  #|     if (typeof res.rowsWritten === 'number') changes = res.rowsWritten;
  #|     else if (typeof res.changes === 'number') changes = res.changes;
  #|     else if (typeof res.changes === 'function') changes = Number(res.changes());
  #|     else changes = scalar('SELECT changes() AS changes');
  #|     if (res.lastInsertRowid !== undefined && res.lastInsertRowid !== null) {
  #|       lastId = Number(res.lastInsertRowid);
  #|     } else if (res.lastInsertRowId !== undefined && res.lastInsertRowId !== null) {
  #|       lastId = Number(res.lastInsertRowId);
  #|     } else if (res.last_row_id !== undefined && res.last_row_id !== null) {
  #|       lastId = Number(res.last_row_id);
  #|     } else {
  #|       lastId = scalar('SELECT last_insert_rowid() AS id');
  #|     }
  #|   }
  #|   return { last_row_id: lastId, changes: changes };
  #| }

///|
fn json_to_sql_rows(raw : String) -> Array[Map[String, Json]] {
  let out : Array[Map[String, Json]] = []
  let parsed = @json.parse(raw) catch { _ => return out }
  match parsed {
    Array(items) =>
      for item in items {
        match item {
          Object(row) => out.push(row)
          _ => ()
        }
      }
    _ => ()
  }
  out
}

///|
pub fn sql_all_json(
  sql : SqlHandle,
  query : String,
  params : Array[SqlParam],
) -> Array[Map[String, Json]] {
  let raw = sql_all_json_raw(sql, query, sql_params_to_js(params))
  json_to_sql_rows(raw)
}

///|
pub fn sql_first_json(
  sql : SqlHandle,
  query : String,
  params : Array[SqlParam],
) -> Map[String, Json]? {
  let raw = sql_first_json_raw(sql, query, sql_params_to_js(params))
  let parsed = @json.parse(raw) catch { _ => return None }
  match parsed {
    Object(row) => Some(row)
    _ => None
  }
}

///|
pub fn sql_run(
  sql : SqlHandle,
  query : String,
  params : Array[SqlParam],
) -> SqlRunResult {
  let raw = sql_run_raw(sql, query, sql_params_to_js(params))
  {
    last_row_id: js_get_int(raw, "last_row_id", 0),
    changes: js_get_int(raw, "changes", 0),
  }
}
