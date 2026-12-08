const PDFDocument = require('pdfkit');
const fs = require('fs');
const path = require('path');
const QRCode = require('qrcode');
const { pool: db } = require('../config/database');
const { cartLineTotal, orderUnitValueSql, sumOrderItemTotals, sanitizeOrderNumber } = require('./helpers');

const INVOICE_DIR = path.resolve(__dirname, '../../uploads/invoice');
const LEGACY_INVOICE_DIR = path.resolve(__dirname, '../uploads/invoice');
const DEFAULT_LOGO = path.resolve(__dirname, '../../assets/applogo.png');
const DEFAULT_COMPANY_NAME = 'Areeva Products & Services Pvt. Ltd.';

const STATE_CODES = {
  'jammu and kashmir': '01',
  'himachal pradesh': '02',
  punjab: '03',
  chandigarh: '04',
  uttarakhand: '05',
  haryana: '06',
  delhi: '07',
  rajasthan: '08',
  'uttar pradesh': '09',
  bihar: '10',
  sikkim: '11',
  'arunachal pradesh': '12',
  nagaland: '13',
  manipur: '14',
  mizoram: '15',
  tripura: '16',
  meghalaya: '17',
  assam: '18',
  'west bengal': '19',
  jharkhand: '20',
  odisha: '21',
  orissa: '21',
  chhattisgarh: '22',
  'madhya pradesh': '23',
  gujarat: '24',
  maharashtra: '27',
  karnataka: '29',
  goa: '30',
  kerala: '32',
  'tamil nadu': '33',
  puducherry: '34',
  telangana: '36',
  'andhra pradesh': '37',
};

function invoicePublicPath(orderId) {
  return `/uploads/invoice/INV${orderId}.pdf`;
}

function invoiceDiskPath(orderId, directory = INVOICE_DIR) {
  return path.join(directory, `INV${orderId}.pdf`);
}

function fileLooksLikePdf(filePath) {
  try {
    if (!fs.existsSync(filePath)) return false;
    const fd = fs.openSync(filePath, 'r');
    const header = Buffer.alloc(4);
    fs.readSync(fd, header, 0, 4, 0);
    fs.closeSync(fd);
    return header.toString() === '%PDF';
  } catch (_) {
    return false;
  }
}

function money(value) {
  return Number(value || 0).toLocaleString('en-IN', {
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  });
}

function formatInvoiceDate(value) {
  if (!value) return '';
  const date = value instanceof Date ? value : new Date(String(value).replace(' ', 'T'));
  if (Number.isNaN(date.getTime())) return String(value);
  const months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];
  return `${String(date.getDate()).padStart(2, '0')}-${months[date.getMonth()]}-${date.getFullYear()}`;
}

function isGstin(value) {
  return /^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/i.test(String(value || '').trim());
}

function gstStateCode(gstin, stateName) {
  if (isGstin(gstin)) return String(gstin).trim().slice(0, 2);
  const key = String(stateName || '').trim().toLowerCase();
  return STATE_CODES[key] || '';
}

function panFromGstin(gstin) {
  return isGstin(gstin) ? String(gstin).trim().toUpperCase().slice(2, 12) : '';
}

function resolveCompanyName(settings) {
  const name = String(settings.company_name || '').trim();
  if (!name || name === 'Products & Services Pvt. Ltd.') return DEFAULT_COMPANY_NAME;
  return name;
}

function resolveLogoPath(settings) {
  const raw = String(settings.company_logo_url || '').trim();
  const candidates = [];
  if (raw && !/^https?:\/\//i.test(raw)) {
    candidates.push(path.isAbsolute(raw) ? raw : path.resolve(__dirname, '../../', raw.replace(/^\//, '')));
  }
  if (raw.includes('/uploads/')) {
    candidates.push(path.resolve(__dirname, '../../uploads', raw.split('/uploads/')[1]));
  }
  candidates.push(DEFAULT_LOGO);
  return candidates.find((filePath) => filePath && fs.existsSync(filePath)) || null;
}

function amountInWords(amount) {
  const ones = ['', 'ONE', 'TWO', 'THREE', 'FOUR', 'FIVE', 'SIX', 'SEVEN', 'EIGHT', 'NINE', 'TEN', 'ELEVEN', 'TWELVE', 'THIRTEEN', 'FOURTEEN', 'FIFTEEN', 'SIXTEEN', 'SEVENTEEN', 'EIGHTEEN', 'NINETEEN'];
  const tens = ['', '', 'TWENTY', 'THIRTY', 'FORTY', 'FIFTY', 'SIXTY', 'SEVENTY', 'EIGHTY', 'NINETY'];

  const twoDigits = (num) => {
    if (num < 20) return ones[num];
    return `${tens[Math.floor(num / 10)]}${num % 10 ? ` ${ones[num % 10]}` : ''}`.trim();
  };

  const threeDigits = (num) => {
    if (num < 100) return twoDigits(num);
    return `${ones[Math.floor(num / 100)]} HUNDRED${num % 100 ? ` ${twoDigits(num % 100)}` : ''}`;
  };

  const rupees = Math.floor(Math.abs(Number(amount) || 0));
  const paise = Math.round((Math.abs(Number(amount) || 0) - rupees) * 100);
  if (rupees === 0 && paise === 0) return 'INR ZERO ONLY';

  const crore = Math.floor(rupees / 10000000);
  const lakh = Math.floor((rupees % 10000000) / 100000);
  const thousand = Math.floor((rupees % 100000) / 1000);
  const hundred = rupees % 1000;
  const parts = [];
  if (crore) parts.push(`${threeDigits(crore)} CRORE`);
  if (lakh) parts.push(`${threeDigits(lakh)} LAKH`);
  if (thousand) parts.push(`${threeDigits(thousand)} THOUSAND`);
  if (hundred) parts.push(threeDigits(hundred));
  let words = `INR ${parts.join(' ')}`.replace(/\s+/g, ' ').trim();
  if (paise) words += ` AND ${twoDigits(paise)} PAISE`;
  return `${words} ONLY`;
}

function lineInclusiveAmount(item) {
  if (item.TOTAL_PRICE != null && item.TOTAL_PRICE !== '') return Number(item.TOTAL_PRICE) || 0;
  return cartLineTotal(item.PROD_SP, item.QUANTITY, item.PU_PROD_UNIT_VALUE);
}

function splitTax(item, useIgst) {
  const inclusive = lineInclusiveAmount(item);
  const cgstRate = parseFloat(item.PROD_CGST || 0);
  const sgstRate = parseFloat(item.PROD_SGST || 0);
  const igstRate = parseFloat(item.PROD_IGST || 0) || (cgstRate + sgstRate);
  const taxRate = useIgst ? igstRate : (cgstRate + sgstRate);
  const taxable = taxRate > 0 ? inclusive / (1 + taxRate / 100) : inclusive;
  const cgst = useIgst ? 0 : taxable * cgstRate / 100;
  const sgst = useIgst ? 0 : taxable * sgstRate / 100;
  const igst = useIgst ? taxable * igstRate / 100 : 0;
  return {
    inclusive,
    taxable,
    cgstRate: useIgst ? 0 : cgstRate,
    sgstRate: useIgst ? 0 : sgstRate,
    igstRate: useIgst ? igstRate : 0,
    cgst,
    sgst,
    igst,
  };
}

function drawBox(doc, x, y, w, h) {
  doc.rect(x, y, w, h).stroke('#000000');
}

function drawLabelValue(doc, label, value, x, y, width) {
  doc.font('Helvetica').fontSize(7.5).fillColor('#000000');
  doc.text(`${label}`, x, y, { width: 78, continued: false });
  doc.text(`: ${value || ''}`, x + 78, y, { width: width - 78 });
}

async function loadAppSettings() {
  const [appSettings] = await db.promise().query(`
    SELECT
      app_name, company_name, company_address, support_number, support_email, gstin,
      company_logo_url, invoice_note, invoice_footer_text, invoice_prefix,
      default_currency, tax_label_cgst, tax_label_sgst, payment_terms_text
    FROM app_settings
    LIMIT 1
  `);

  return appSettings[0] || {
    app_name: 'Shoppurs Shop',
    company_name: DEFAULT_COMPANY_NAME,
    company_address: 'Hari Nagar, New Delhi, Delhi 110058, India',
    support_number: '9810162596',
    support_email: 'shop.westdelhi@shoppurs.in',
    gstin: '07AAPCA4055P1Z3',
    company_logo_url: null,
    invoice_note: null,
    invoice_footer_text: 'Thank you for shopping at Shoppurs.',
    invoice_prefix: 'INV',
    default_currency: 'INR',
    tax_label_cgst: 'CGST',
    tax_label_sgst: 'SGST',
    payment_terms_text: 'Payment Method: Cash',
  };
}

async function loadRetailer(order) {
  if (!order?.CO_RET_ID && !order?.MOBILE) return null;
  const [rows] = await db.promise().query(
    `SELECT RET_ID, RET_NAME, RET_SHOP_NAME, RET_GST_NO, RET_ADDRESS, RET_CITY, RET_STATE,
            RET_COUNTRY, RET_PIN_CODE, RET_MOBILE_NO
     FROM retailer_info
     WHERE RET_ID = ? OR RET_MOBILE_NO = ?
     LIMIT 1`,
    [order.CO_RET_ID || 0, order.MOBILE || '']
  );
  return rows[0] || null;
}

async function generateInvoicePDF({ order, orderItems, invoiceNumber }) {
  try {
    const settings = await loadAppSettings();
    const retailer = await loadRetailer(order);
    const companyName = resolveCompanyName(settings);
    const logoPath = resolveLogoPath(settings);
    const companyGstin = settings.gstin || '';
    const companyStateCode = gstStateCode(companyGstin, 'Delhi');
    const receiverGstin = retailer?.RET_GST_NO || order.GSTIN || '';
    const receiverState = order.DELIVERY_STATE || retailer?.RET_STATE || order.PROVINCE || '';
    const receiverStateCode = gstStateCode(receiverGstin, receiverState);
    const useIgst = Boolean(companyStateCode && receiverStateCode && companyStateCode !== receiverStateCode);

    if (!fs.existsSync(INVOICE_DIR)) fs.mkdirSync(INVOICE_DIR, { recursive: true });
    const filePath = path.join(INVOICE_DIR, `${invoiceNumber}.pdf`);
    const doc = new PDFDocument({ size: 'A4', margin: 16 });
    const stream = doc.pipe(fs.createWriteStream(filePath));

    const pageWidth = doc.page.width;
    const pageHeight = doc.page.height;
    const left = 16;
    const right = pageWidth - 16;
    const width = right - left;
    const mid = left + width / 2;

    doc.lineWidth(0.8).strokeColor('#000000').fillColor('#000000');

    // Company logo and name stay at the top of the invoice.
    if (logoPath) {
      try {
        doc.image(logoPath, left, 14, { width: 42, height: 42 });
      } catch (_) {
        // Keep the invoice generation going if the logo file cannot be drawn.
      }
    }
    doc.font('Helvetica-Bold').fontSize(13).text(companyName, left + 50, 18, { width: width - 130 });
    doc.font('Helvetica').fontSize(8).text(settings.app_name || 'Shoppurs Shop', left + 50, 36, { width: width - 130 });

    const qrPayload = String(order.ORDER_NUMBER || invoiceNumber || order.ORDER_ID || '').trim();
    if (qrPayload) {
      try {
        const qrPng = await QRCode.toBuffer(qrPayload, {
          type: 'png',
          margin: 1,
          width: 160,
          errorCorrectionLevel: 'M',
        });
        doc.image(qrPng, right - 58, 8, { width: 54, height: 54 });
      } catch (qrError) {
        console.error('Invoice QR generation error:', qrError);
      }
    }

    let y = 68;
    const headerHeight = 108;
    drawBox(doc, left, y, width, headerHeight);
    doc.moveTo(mid, y).lineTo(mid, y + headerHeight).stroke();

    doc.font('Helvetica').fontSize(7.5);
    const addressLines = [
      `Branch Name & Address : ${companyName}`,
      settings.company_address || '',
      `PIN No: ${(String(settings.company_address || '').match(/\b\d{6}\b/) || [''])[0]}`,
      `GST No : ${companyGstin}`,
      `Ph: ${settings.support_number || ''}    Email: ${settings.support_email || ''}`,
    ];
    doc.text(addressLines.filter(Boolean).join('\n'), left + 6, y + 8, { width: width / 2 - 12, lineGap: 2 });

    doc.font('Helvetica-Bold').fontSize(12).text('TAX INVOICE', mid, y + 8, { width: width / 2, align: 'center' });
    doc.font('Helvetica').fontSize(8).text('(See Rule (46))', mid, y + 24, { width: width / 2, align: 'center' });
    doc.font('Helvetica-Bold').fontSize(8).text('ORIGINAL FOR RECIPIENT', mid, y + 36, { width: width / 2, align: 'center' });
    doc.moveTo(mid, y + 50).lineTo(right, y + 50).stroke();

    const invoiceDate = formatInvoiceDate(order.CREATED_DATE || order.CO_DATE);
    const meta = [
      ['Invoice No.', invoiceNumber],
      ['Invoice Date', invoiceDate],
      ['System Order No', sanitizeOrderNumber(order.ORDER_NUMBER)],
      ['Payment Mode', String(order.PAYMENT_METHOD || 'COD').toUpperCase()],
    ];
    meta.forEach((row, index) => {
      drawLabelValue(doc, row[0], row[1], mid + 6, y + 56 + index * 12, width / 2 - 12);
    });

    y += headerHeight;
    const partyHeight = 132;
    drawBox(doc, left, y, width, partyHeight);
    doc.moveTo(mid, y).lineTo(mid, y + partyHeight).stroke();

    const receiverName = retailer?.RET_SHOP_NAME || retailer?.RET_NAME || order.USERNAME || '';
    const receiverAddress = [
      order.DELIVERY_ADDRESS || retailer?.RET_ADDRESS || order.USER_ADDRESS || '',
      [order.DELIVERY_CITY || retailer?.RET_CITY, order.DELIVERY_STATE || retailer?.RET_STATE, order.DELIVERY_PINCODE || retailer?.RET_PIN_CODE]
        .filter(Boolean)
        .join(', '),
    ].filter(Boolean).join('\n');
    const receiverPhone = order.MOBILE || retailer?.RET_MOBILE_NO || '';
    const receiverCity = order.DELIVERY_CITY || retailer?.RET_CITY || order.CITY || '';
    const receiverCountry = order.DELIVERY_COUNTRY || retailer?.RET_COUNTRY || 'India';
    const receiverPin = order.DELIVERY_PINCODE || retailer?.RET_PIN_CODE || order.ZIP || '';

    const drawParty = (title, x) => {
      doc.font('Helvetica-Bold').fontSize(8).text(title, x + 6, y + 6, { width: width / 2 - 12 });
      doc.font('Helvetica').fontSize(7.5).text(receiverName, x + 6, y + 18, { width: width / 2 - 12 });
      const rows = [
        ['Address', receiverAddress],
        ['Tel No', receiverPhone],
        ['City', `${receiverCity}${receiverState ? `          State : ${receiverState}` : ''}`],
        ['Country', `${receiverCountry}          PIN : ${receiverPin}`],
        ['GST No/UIN', `${receiverGstin || '-'}          State Code : ${receiverStateCode || '-'}`],
        ['PAN', panFromGstin(receiverGstin) || '-'],
      ];
      let rowY = y + 32;
      rows.forEach(([label, value]) => {
        doc.font('Helvetica').fontSize(7.5).text(label, x + 6, rowY, { width: 62 });
        doc.text(`: ${value || ''}`, x + 68, rowY, { width: width / 2 - 78 });
        rowY += label === 'Address' ? 28 : 12;
      });
    };

    drawParty('Details of Receiver (Place of Supply)', left);
    drawParty('Details of Consignee (Ship to)', mid);

    y += partyHeight;
    const tableTop = y;
    const cols = [
      { key: 'no', title: 'No.', width: 24, align: 'center' },
      { key: 'code', title: 'Product Code', width: 62, align: 'left' },
      { key: 'name', title: 'Item Name', width: 128, align: 'left' },
      { key: 'unit', title: 'Unit', width: 42, align: 'center' },
      { key: 'hsn', title: 'HSN Code', width: 58, align: 'center' },
      { key: 'qty', title: 'Qty', width: 32, align: 'right' },
      { key: 'taxType', title: 'Tax Type', width: 48, align: 'center' },
      { key: 'taxRate', title: 'Tax Rate', width: 42, align: 'right' },
      { key: 'taxable', title: 'Taxable Amount', width: width - (24 + 62 + 128 + 42 + 58 + 32 + 48 + 42), align: 'right' },
    ];

    const drawTableHeader = (headerY) => {
      doc.rect(left, headerY, width, 22).fillAndStroke('#f3f3f3', '#000000');
      let x = left;
      doc.fillColor('#000000').font('Helvetica-Bold').fontSize(7);
      cols.forEach((col) => {
        doc.text(col.title, x + 3, headerY + 7, { width: col.width - 6, align: col.align });
        x += col.width;
        if (x < right) doc.moveTo(x, headerY).lineTo(x, headerY + 22).stroke();
      });
    };

    drawTableHeader(y);
    y += 22;

    let totalTaxable = 0;
    let totalCGST = 0;
    let totalSGST = 0;
    let totalIGST = 0;
    let totalInclusive = 0;

    const drawItemRow = (item, index, rowY) => {
      const tax = splitTax(item, useIgst);
      totalTaxable += tax.taxable;
      totalCGST += tax.cgst;
      totalSGST += tax.sgst;
      totalIGST += tax.igst;
      totalInclusive += tax.inclusive;

      const taxType = useIgst ? 'IGST' : 'CGST\nSGST';
      const taxRate = useIgst
        ? String(tax.igstRate)
        : `${tax.cgstRate}\n${tax.sgstRate}`;
      const taxableText = useIgst
        ? money(tax.taxable)
        : `${money(tax.taxable)}\n${money(tax.taxable)}`;
      const rowHeight = 28;
      let x = left;
      const values = [
        String(index + 1),
        item.PROD_CODE || '',
        item.PROD_NAME || '',
        item.PU_PROD_UNIT || '',
        item.PROD_HSN_CODE || '',
        String(item.QUANTITY ?? ''),
        taxType,
        taxRate,
        taxableText,
      ];
      doc.font('Helvetica').fontSize(7).fillColor('#000000');
      cols.forEach((col, colIndex) => {
        doc.text(values[colIndex], x + 3, rowY + 4, {
          width: col.width - 6,
          align: col.align,
          height: rowHeight - 6,
        });
        x += col.width;
      });
      doc.lineWidth(0.8).strokeColor('#000000');
      doc.rect(left, rowY, width, rowHeight).stroke();
      let lineX = left;
      cols.forEach((col) => {
        lineX += col.width;
        if (lineX < right) doc.moveTo(lineX, rowY).lineTo(lineX, rowY + rowHeight).stroke();
      });
      return rowHeight;
    };

    (orderItems || []).forEach((item, index) => {
      if (y > pageHeight - 210) {
        doc.rect(left, tableTop, width, y - tableTop).stroke();
        doc.addPage();
        y = 20;
        drawTableHeader(y);
        y += 22;
      }
      y += drawItemRow(item, index, y);
    });

    const totalsStart = Math.max(y, pageHeight - 250);
    if (totalsStart > y) {
      let lineX = left;
      cols.forEach((col) => {
        doc.moveTo(lineX, y).lineTo(lineX, totalsStart).stroke();
        lineX += col.width;
      });
      doc.moveTo(right, y).lineTo(right, totalsStart).stroke();
      y = totalsStart;
    }

    const uniqueRates = (key) => [...new Set((orderItems || []).map((item) => Number(item[key] || 0)).filter((rate) => rate > 0))];
    const rateLabel = (name, rates) => (rates.length === 1 ? `${name} ${rates[0]}%` : name);
    const igstRates = uniqueRates('PROD_IGST');
    const cgstRates = uniqueRates('PROD_CGST');
    const sgstRates = uniqueRates('PROD_SGST');
    const totalRows = [
      ['Sub Total', money(totalTaxable)],
      ['Grand Total', money(totalTaxable)],
      ['CESS 0%', money(0)],
      [useIgst ? rateLabel('IGST', igstRates.length ? igstRates : [...new Set([...cgstRates, ...sgstRates])]) : 'IGST 0%', money(totalIGST)],
      [useIgst ? 'CGST 0%' : rateLabel('CGST', cgstRates), money(totalCGST)],
      [useIgst ? 'SGST/UTGST 0%' : rateLabel('SGST/UTGST', sgstRates), money(totalSGST)],
      ['Total Tax', money(totalCGST + totalSGST + totalIGST)],
      ['TCS', money(0)],
      ['Total Invoice Amt', money(totalInclusive || order.ORDER_TOTAL || 0)],
    ];

    const totalsLabelX = left + cols.slice(0, 6).reduce((sum, col) => sum + col.width, 0);
    totalRows.forEach((row, index) => {
      const rowY = y + index * 13;
      doc.rect(totalsLabelX, rowY, right - totalsLabelX, 13).stroke();
      doc.font(index === totalRows.length - 1 ? 'Helvetica-Bold' : 'Helvetica').fontSize(7.5);
      doc.text(row[0], totalsLabelX + 4, rowY + 3, { width: 90 });
      doc.text(row[1], right - 78, rowY + 3, { width: 72, align: 'right' });
    });
    doc.rect(left, y, totalsLabelX - left, totalRows.length * 13).stroke();
    y += totalRows.length * 13;

    const invoiceAmount = totalInclusive || Number(order.ORDER_TOTAL || 0);
    doc.rect(left, y, width, 28).stroke();
    doc.font('Helvetica').fontSize(7.5).text(`Rupee in Word : ${amountInWords(invoiceAmount)}`, left + 6, y + 6, {
      width: width - 150,
    });
    doc.font('Helvetica-Bold').fontSize(7.5).text(`for ${companyName}`, right - 150, y + 6, {
      width: 144,
      align: 'right',
    });
    y += 28;

    doc.rect(left, y, width, 22).stroke();
    doc.font('Helvetica').fontSize(7.5).text(`Regd. Office Address : ${settings.company_address || ''}`, left + 6, y + 7, {
      width: width - 150,
    });
    doc.font('Helvetica-Bold').fontSize(7.5).text('AUTHORISED SIGNATORY', right - 150, y + 7, {
      width: 144,
      align: 'right',
    });
    y += 22;

    const footerNote = settings.invoice_footer_text || settings.invoice_note || 'Thank you for shopping at Shoppurs.';
    doc.rect(left, y, width, 62).stroke();
    doc.font('Helvetica').fontSize(6.5).text(
      'Certified that all the particulars shown above in the invoice are true and correct in all respects and the goods on which the tax charged and collected are in accordance with the Provision of GST Act and Rule made there under. It is also Certified that our Registration under GST Act is not subject to any Suspension/Cancellation and it is valid as on the date of this invoice',
      left + 6,
      y + 5,
      { width: width - 12 }
    );
    doc.text(footerNote, left + 6, y + 32, { width: width - 12 });
    doc.text('This supply is not covered under Reverse Charge.', left + 6, y + 44, { width: width - 12 });
    doc.text(`Received goods as per Invoice No. ${invoiceNumber} dated ${invoiceDate}`, left + 6, y + 53, { width: width - 12 });

    doc.end();
    await new Promise((resolve, reject) => {
      stream.on('finish', resolve);
      stream.on('error', reject);
    });

    return filePath;
  } catch (error) {
    console.error('Error generating invoice PDF:', error);
    throw error;
  }
}

async function loadInvoiceOrder(orderId) {
  const [orderDetails] = await db.promise().query(
    `SELECT co.CO_ID as ORDER_ID, co.CO_NO as ORDER_NUMBER, co.CO_CUST_CODE as USER_ID,
            co.CO_TOTAL_AMT as ORDER_TOTAL, co.CO_STATUS as ORDER_STATUS,
            co.CO_DELIVERY_ADDRESS as DELIVERY_ADDRESS, co.CO_DELIVERY_CITY as DELIVERY_CITY,
            co.CO_DELIVERY_STATE as DELIVERY_STATE, co.CO_DELIVERY_COUNTRY as DELIVERY_COUNTRY,
            co.CO_PINCODE as DELIVERY_PINCODE, co.CO_PAYMENT_MODE as PAYMENT_METHOD,
            co.CO_RET_ID, co.INVOICE_URL, co.CREATED_DATE, co.CO_DATE,
            co.CO_CUST_NAME as USERNAME, co.CO_CUST_MOBILE as MOBILE,
            u.EMAIL, u.ADDRESS as USER_ADDRESS, u.CITY, u.PROVINCE, u.ZIP
     FROM cust_order co
     LEFT JOIN user_info u ON co.CO_CUST_MOBILE = u.MOBILE
     WHERE co.CO_ID = ?`,
    [orderId]
  );
  if (orderDetails.length === 0) return null;

  const [orderItems] = await db.promise().query(
    `SELECT cod.PROD_ID, cod.COD_QTY as QUANTITY, cod.PROD_SP as UNIT_PRICE,
            ${orderUnitValueSql('cod')} as PU_PROD_UNIT_VALUE,
            cod.PROD_NAME, cod.PROD_CODE, cod.PROD_MRP as PROD_MRP,
            cod.PROD_SP, cod.PROD_IMAGE_1, cod.PROD_IMAGE_2, cod.PROD_IMAGE_3,
            cod.PROD_UNIT as PU_PROD_UNIT,
            COALESCE(p.PROD_HSN_CODE, '') as PROD_HSN_CODE,
            COALESCE(cod.PROD_CGST, p.PROD_CGST, 0) as PROD_CGST,
            COALESCE(cod.PROD_SGST, p.PROD_SGST, 0) as PROD_SGST,
            COALESCE(cod.PROD_IGST, p.PROD_IGST, 0) as PROD_IGST
     FROM cust_order_details cod
     LEFT JOIN product_master p ON cod.PROD_ID = p.PROD_ID
     WHERE cod.COD_CO_ID = ?`,
    [orderId]
  );

  orderItems.forEach((item) => {
    item.TOTAL_PRICE = cartLineTotal(item.PROD_SP, item.QUANTITY, item.PU_PROD_UNIT_VALUE);
  });

  const order = orderDetails[0];
  order.ORDER_TOTAL = sumOrderItemTotals(orderItems);

  return { order, orderItems };
}

async function ensureInvoicePdf(orderId, { required = false } = {}) {
  const id = Number(orderId);
  if (!id) return null;

  const loaded = await loadInvoiceOrder(id);
  if (!loaded) return null;

  const { order, orderItems } = loaded;
  const invoiceNumber = `INV${id}`;
  const [existingInvoice] = await db.promise().query(
    'SELECT INVM_ID FROM invoice_master WHERE INVM_NO = ? LIMIT 1',
    [invoiceNumber]
  );
  const status = String(order.ORDER_STATUS || '').toLowerCase();
  const shouldHaveInvoice = required || status === 'delivered' || Boolean(order.INVOICE_URL) || existingInvoice.length > 0;
  if (!shouldHaveInvoice) return null;

  if (!fs.existsSync(INVOICE_DIR)) fs.mkdirSync(INVOICE_DIR, { recursive: true });
  await generateInvoicePDF({ order, orderItems, invoiceNumber });

  const publicPath = invoicePublicPath(id);
  if (order.INVOICE_URL !== publicPath) {
    await db.promise().query(
      'UPDATE cust_order SET INVOICE_URL = ? WHERE CO_ID = ?',
      [publicPath, id]
    );
  }

  let totalCGST = 0;
  let totalSGST = 0;
  let totalIGST = 0;
  orderItems.forEach((item) => {
    const tax = splitTax(item, false);
    totalCGST += tax.cgst;
    totalSGST += tax.sgst;
    totalIGST += tax.igst;
  });
  const totalTaxAmount = totalCGST + totalSGST + totalIGST;
  const orderTotal = Number(order.ORDER_TOTAL) || sumOrderItemTotals(orderItems);

  if (existingInvoice.length === 0) {
    const [invoiceResult] = await db.promise().query(
      `INSERT INTO invoice_master (
        INVM_NO, INVM_TRANS_ID, INVM_DATE, INVM_CUST_ID, INVM_CUST_NAME, INVM_CUST_ADDRESS, INVM_CUST_MOBILE, INVM_CUST_GST,
        INVM_TOT_CGST, INVM_TOT_SGST, INVM_TOT_IGST, INVM_TOT_DISCOUNT_AMOUNT, INVM_TOT_TAX_AMOUNT, INVM_TOT_AMOUNT, INVM_TOT_NET_PAYABLE,
        INVM_STATUS, INVM_PAYMENT_MODE, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE
      ) VALUES (?, ?, NOW(), ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NOW(), NOW())`,
      [
        invoiceNumber,
        `TR${id}`,
        order.USER_ID,
        order.USERNAME,
        order.USER_ADDRESS || order.DELIVERY_ADDRESS,
        order.MOBILE,
        '',
        totalCGST.toFixed(2),
        totalSGST.toFixed(2),
        totalIGST.toFixed(2),
        0,
        totalTaxAmount.toFixed(2),
        orderTotal,
        orderTotal,
        'active',
        String(order.PAYMENT_METHOD || 'cod').toLowerCase(),
        'system',
        'system',
      ]
    );
    const invoiceId = invoiceResult.insertId;
    for (const item of orderItems) {
      const tax = splitTax(item, false);
      await db.promise().query(
        `INSERT INTO invoice_detail (INVD_INVM_ID, INVD_PROD_ID, INVD_PROD_CODE, INVD_PROD_NAME, INVD_PROD_UNIT, INVD_QTY, INVD_HSN_CODE, INVD_MRP, INVD_SP, INVD_DISCOUNT_PERCENTAGE, INVD_DISCOUNT_AMOUNT, INVD_CGST, INVD_SGST, INVD_IGST, INVD_PROD_IMAGE_1, INVD_PROD_IMAGE_2, INVD_PROD_IMAGE_3, INVD_TAMOUNT, INVD_PROD_STATUS, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, ?, 'A', ?, ?, NOW(), NOW())`,
        [invoiceId, item.PROD_ID, item.PROD_CODE, item.PROD_NAME, item.PU_PROD_UNIT, item.QUANTITY, item.PROD_HSN_CODE, item.PROD_MRP, item.PROD_SP, tax.cgst.toFixed(2), tax.sgst.toFixed(2), tax.igst.toFixed(2), item.PROD_IMAGE_1, item.PROD_IMAGE_2, item.PROD_IMAGE_3, item.TOTAL_PRICE, 'system', 'system']
      );
    }
  } else {
    const invoiceId = existingInvoice[0].INVM_ID;
    await db.promise().query(
      `UPDATE invoice_master SET
        INVM_TOT_CGST = ?, INVM_TOT_SGST = ?, INVM_TOT_IGST = ?,
        INVM_TOT_TAX_AMOUNT = ?, INVM_TOT_AMOUNT = ?, INVM_TOT_NET_PAYABLE = ?,
        UPDATED_DATE = NOW()
       WHERE INVM_ID = ?`,
      [
        totalCGST.toFixed(2),
        totalSGST.toFixed(2),
        totalIGST.toFixed(2),
        totalTaxAmount.toFixed(2),
        orderTotal,
        orderTotal,
        invoiceId,
      ]
    );
    await db.promise().query('DELETE FROM invoice_detail WHERE INVD_INVM_ID = ?', [invoiceId]);
    for (const item of orderItems) {
      const tax = splitTax(item, false);
      await db.promise().query(
        `INSERT INTO invoice_detail (INVD_INVM_ID, INVD_PROD_ID, INVD_PROD_CODE, INVD_PROD_NAME, INVD_PROD_UNIT, INVD_QTY, INVD_HSN_CODE, INVD_MRP, INVD_SP, INVD_DISCOUNT_PERCENTAGE, INVD_DISCOUNT_AMOUNT, INVD_CGST, INVD_SGST, INVD_IGST, INVD_PROD_IMAGE_1, INVD_PROD_IMAGE_2, INVD_PROD_IMAGE_3, INVD_TAMOUNT, INVD_PROD_STATUS, CREATED_BY, UPDATED_BY, CREATED_DATE, UPDATED_DATE)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, ?, ?, ?, ?, ?, ?, 'A', ?, ?, NOW(), NOW())`,
        [invoiceId, item.PROD_ID, item.PROD_CODE, item.PROD_NAME, item.PU_PROD_UNIT, item.QUANTITY, item.PROD_HSN_CODE, item.PROD_MRP, item.PROD_SP, tax.cgst.toFixed(2), tax.sgst.toFixed(2), tax.igst.toFixed(2), item.PROD_IMAGE_1, item.PROD_IMAGE_2, item.PROD_IMAGE_3, item.TOTAL_PRICE, 'system', 'system']
      );
    }
  }

  return publicPath;
}

module.exports = { generateInvoicePDF, ensureInvoicePdf, invoicePublicPath };
