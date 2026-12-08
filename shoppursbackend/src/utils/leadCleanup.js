const ACTIVE_LEAD_STATUS_SQL =
  "(CUSTLD_DEL_STATUS IS NULL OR CUSTLD_DEL_STATUS NOT IN ('Y', 'deleted', 'inactive'))";

async function markLeadsConvertedByMobile(dbOrConn, mobile) {
  if (mobile === undefined || mobile === null || String(mobile).trim() === '') {
    return 0;
  }

  const [result] = await dbOrConn.query(
    `UPDATE cust_lead
     SET CUSTLD_DEL_STATUS = 'deleted', UPDATED_DATE = NOW()
     WHERE CAST(CUSTLD_MOBILE_NO AS CHAR) = CAST(? AS CHAR)
       AND ${ACTIVE_LEAD_STATUS_SQL}`,
    [String(mobile).trim()]
  );
  return result.affectedRows || 0;
}

async function removeLeadsAlreadyCustomers(dbOrConn) {
  const [result] = await dbOrConn.query(
    `UPDATE cust_lead cl
     INNER JOIN user_info u
       ON CAST(cl.CUSTLD_MOBILE_NO AS CHAR) = CAST(u.MOBILE AS CHAR)
     SET cl.CUSTLD_DEL_STATUS = 'deleted', cl.UPDATED_DATE = NOW()
     WHERE ${ACTIVE_LEAD_STATUS_SQL.replace(/CUSTLD_DEL_STATUS/g, 'cl.CUSTLD_DEL_STATUS')}`
  );
  return result.affectedRows || 0;
}

module.exports = {
  markLeadsConvertedByMobile,
  removeLeadsAlreadyCustomers,
};
