# Outbound

مدیر تونل‌های WireGuard با چند خروجی و پنل وب.

روی یک سرور چند خروجی WireGuard اجرا کنید، ترافیک علامت‌دار را از خروجی دلخواه بفرستید و همه‌چیز را از منوی ترمینال یا مرورگر مدیریت کنید. مسیریابی **fail-closed** است: اگر تونل قطع شود، ترافیک نشت نمی‌کند.

## نصب سریع

```bash
curl -fsSL https://raw.githubusercontent.com/HiccupRYU/Outbound/main/wg-manager-with-panel.sh -o wg-manager-with-panel.sh
sudo bash wg-manager-with-panel.sh
sudo outbound
```

## امکانات
- راه‌اندازی تکی/گروهی/بهترین تونل، مدیریت، جایگزینی، بررسی سلامت
- خروجی JSON برای Xray، بکاپ و بازگردانی، Watchdog، بهینه‌سازی BBR
- پنل وب با پینگ زنده، نمودار ترافیک، لاگ و ترمینال
- آپدیت از گیت‌هاب با بکاپ و بررسی صحت

⚠️ فایل بکاپ شامل کلید خصوصی است؛ آن را خصوصی نگه دارید.

مجوز: AGPL-3.0 — Based on BackPack by Amin Mohammadi (AminMGMT) https://github.com/AminMGMT/BackPack
