// «Konstrukt» — xuddi shu dastur, boshqa biznes uchun: o'z serveri, o'z admini va xodimlari.
// Sayt: https://kaomebel.github.io/kao-reels/konstrukt/  (scripts/build-web.js shu papkani yig'adi)
//
// Bir telefonda ikkala ilova ham o'rnatilsa, ma'lumotlari aralashib ketmasligi uchun
// bu nusxaning telefon xotirasidagi (localStorage, IndexedDB) barcha yozuvlari «tb:» bilan boshlanadi.
(function () {
  var P = 'tb:';
  try {
    var S = Storage.prototype, g = S.getItem, s = S.setItem, r = S.removeItem;
    S.getItem = function (k) { return g.call(this, P + k); };
    S.setItem = function (k, v) { return s.call(this, P + k, v); };
    S.removeItem = function (k) { return r.call(this, P + k); };
  } catch (e) { /* */ }
  try {
    var o = IDBFactory.prototype.open, d = IDBFactory.prototype.deleteDatabase;
    IDBFactory.prototype.open = function (n) { var a = [].slice.call(arguments); a[0] = P + n; return o.apply(this, a); };
    IDBFactory.prototype.deleteDatabase = function (n) { return d.call(this, P + n); };
  } catch (e) { /* */ }
})();

window.BT_CONFIG = {
  supabaseUrl: 'https://qxaqayqtpgbujesjjqqt.supabase.co',
  supabaseAnonKey: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6InF4YXFheXF0cGdidWplc2pqcXF0Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTUyMjI2NTQsImV4cCI6MjExMDc5ODY1NH0.rwoyQ2WoLKRUHS6bTe4TZo8BjE584436A6F9805G18U',
  siteUrl: 'https://kaomebel.github.io/kao-reels/konstrukt/',
  // Furnitura do'koni: kategoriya ikonkalarida furnitura ikonkalari birinchi
  iconsFirst: 'fittings',
};
