import 'package:flutter/material.dart' as m;
import 'package:shared_preferences/shared_preferences.dart';

/// اللغة والمظهر (محفوظان محليًا).
class L10n extends m.ChangeNotifier {
  L10n._();
  static final L10n i = L10n._();
  String lang = 'ar';
  String theme = 'dark'; // dark | light | system

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    lang = p.getString('lang') ?? 'ar';
    if (!const ['ar', 'en', 'fr'].contains(lang)) lang = 'ar';
    theme = p.getString('theme') ?? 'dark';
  }

  Future<void> setLang(String v) async {
    lang = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('lang', v);
  }

  Future<void> setTheme(String v) async {
    theme = v;
    notifyListeners();
    (await SharedPreferences.getInstance()).setString('theme', v);
  }

  m.ThemeMode get mode => theme == 'light' ? m.ThemeMode.light : (theme == 'system' ? m.ThemeMode.system : m.ThemeMode.dark);
  bool get rtl => lang == 'ar';

  final Map<String, RegExp> _re = {};

  String tr(String ar) {
    if (lang == 'ar') return ar;
    final idx = lang == 'en' ? 0 : 1;
    final hit = _d[ar];
    if (hit != null) return hit[idx];
    for (final e in _d.entries) {
      if (!e.key.contains('{}')) continue;
      final re = _re.putIfAbsent(e.key, () => RegExp('^' + RegExp.escape(e.key).replaceAll(r'\{\}', '([\\s\\S]*?)') + r'$'));
      final mt = re.firstMatch(ar);
      if (mt == null) continue;
      var out = e.value[idx];
      for (var g = 1; g <= mt.groupCount; g++) {
        out = out.replaceFirst('{}', mt.group(g) ?? '');
      }
      return out;
    }
    return ar;
  }
}

String tr(String ar) => L10n.i.tr(ar);

/// بديل Text يترجم النص تلقائيًا حسب اللغة المختارة.
class Text extends m.StatelessWidget {
  const Text(this.data, {super.key, this.style, this.textAlign, this.textDirection, this.overflow, this.maxLines, this.softWrap});
  final String data;
  final m.TextStyle? style;
  final m.TextAlign? textAlign;
  final m.TextDirection? textDirection;
  final m.TextOverflow? overflow;
  final int? maxLines;
  final bool? softWrap;

  @override
  m.Widget build(m.BuildContext context) => m.ListenableBuilder(
        listenable: L10n.i,
        builder: (c, _) => m.Text(L10n.i.tr(data), style: style, textAlign: textAlign, textDirection: textDirection, overflow: overflow, maxLines: maxLines, softWrap: softWrap),
      );
}

const Map<String, List<String>> _d = {
  "أهلًا بك في AppForge": ["Welcome to AppForge", "Bienvenue sur AppForge"],
  "GitHub Client ID (اختياري)": ["GitHub Client ID (optional)", "GitHub Client ID (facultatif)"],
  "أضف ميزة أو عدّل التطبيق": ["Add a feature or edit the app", "Ajouter une fonction ou modifier l'app"],
  "أنشئ توكن (classic) من GitHub ← Settings ← Developer settings بصلاحيتي repo و workflow.": ["Create a classic token from GitHub → Settings → Developer settings with repo and workflow scopes.", "Créez un jeton classique dans GitHub → Settings → Developer settings avec les droits repo et workflow."],
  "إشعارات النظام معطّلة. فعّلها لـ AppForge من إعدادات أندرويد.": ["System notifications are disabled. Enable them for AppForge in Android settings.", "Les notifications système sont désactivées. Activez-les pour AppForge dans les réglages Android."],
  "إصلاح تلقائي": ["Auto-fix", "Correction auto"],
  "إعادة الربط السريع": ["Re-link quickly", "Relier à nouveau"],
  "إلغاء": ["Cancel", "Annuler"],
  "إنشاء توكن الآن": ["Create a token now", "Créer un jeton"],
  "ابنِ تطبيقي": ["Build my app", "Construire mon app"],
  "اجعله الأساسي": ["Make primary", "Définir par défaut"],
  "اجلب المفتاح من الموقع الرسمي ثم الصقه هنا": ["Get the key from the official site, then paste it here", "Récupérez la clé sur le site officiel puis collez-la ici"],
  "اختبار إشعار": ["Test notification", "Tester une notification"],
  "اشرح الفكرة بأي تفاصيل تحب: الميزات، الألوان، اللغة…": ["Describe the idea in any detail: features, colors, language…", "Décrivez l'idée : fonctions, couleurs, langue…"],
  "اكتب فكرتك بتفصيل أكثر قليلًا.": ["Please describe your idea in a bit more detail.", "Décrivez votre idée avec un peu plus de détails."],
  "اكتب فكرتك، وسيبني الذكاء الاصطناعي التطبيق ويثبّته لك مباشرة.": ["Write your idea and the AI will build and install the app for you.", "Écrivez votre idée : l'IA construit et installe l'app pour vous."],
  "اكتب هذا الكود في صفحة GitHub": ["Enter this code on the GitHub page", "Saisissez ce code sur la page GitHub"],
  "الإشعارات": ["Notifications", "Notifications"],
  "الإعدادات": ["Settings", "Réglages"],
  "الدخول بالكود (بديل)": ["Sign in with a token (alternative)", "Connexion par jeton (alternative)"],
  "الصق مفتاح API هنا": ["Paste the API key here", "Collez la clé API ici"],
  "الطلبات السابقة": ["Previous requests", "Demandes précédentes"],
  "بانتظار موافقتك...": ["Waiting for your approval...", "En attente de votre accord..."],
  "بضغطة موافقة واحدة دون نسخ أي مفتاح": ["One approval tap, no key to copy", "Un seul clic d'accord, sans copier de clé"],
  "تثبيت / تحديث التطبيق": ["Install / update app", "Installer / mettre à jour"],
  "تثبيت التطبيق": ["Install app", "Installer l'app"],
  "تحقق من البناء": ["Check build", "Vérifier la compilation"],
  "تسجيل الخروج من GitHub": ["Sign out of GitHub", "Se déconnecter de GitHub"],
  "تسجيل الدخول بجيت هاب": ["Sign in with GitHub", "Se connecter avec GitHub"],
  "تغيير حساب GitHub": ["Change GitHub account", "Changer de compte GitHub"],
  "تفعيل الإشعارات": ["Enable notifications", "Activer les notifications"],
  "تم الربط ✓": ["Linked ✓", "Relié ✓"],
  "تم الربط ✓ · أساسي": ["Linked ✓ · Primary", "Relié ✓ · Principal"],
  "تم نسخه تلقائيًا. بعد الموافقة ستعود هنا تلقائيًا.": ["Copied automatically. After approval you will return here automatically.", "Copié automatiquement. Après validation, vous reviendrez ici automatiquement."],
  "تنبيهك عند بدء البناء ونجاحه وعند الأخطاء أو نفاد الرصيد/الحد.": ["Get alerts when a build starts, succeeds, fails, or when credit/limits run out.", "Alertes au début, au succès, aux erreurs ou en cas de crédit/limite épuisé."],
  "جارٍ العمل…": ["Working…", "En cours…"],
  "جديد": ["New", "Nouveau"],
  "جلب المفتاح": ["Get the key", "Obtenir la clé"],
  "حذف": ["Delete", "Supprimer"],
  "حذف الربط": ["Unlink", "Délier"],
  "حذف من التطبيق": ["Remove from app", "Retirer de l'app"],
  "حساب GitHub": ["GitHub account", "Compte GitHub"],
  "حفظ": ["Save", "Enregistrer"],
  "دخول": ["Sign in", "Connexion"],
  "رابط تنزيل APK (GitHub)": ["APK download link (GitHub)", "Lien de téléchargement APK (GitHub)"],
  "ربط الذكاء الاصطناعي": ["AI linking", "Liaison IA"],
  "ربط سريع بضغطة واحدة": ["Quick one-tap link", "Liaison rapide en un clic"],
  "سجل العمل": ["Activity log", "Journal d'activité"],
  "سجّل الدخول بحساب GitHub لتبدأ": ["Sign in with GitHub to start", "Connectez-vous avec GitHub pour commencer"],
  "سيتحول المستودع إلى عام (Public) ليتمكن أي شخص من تنزيل التطبيق عبر الرابط. سيصبح الكود (وكذلك مفتاح توقيع التطبيق) ظاهرًا للجميع. متابعة؟": ["The repository will become Public so anyone can download the app via the link. The code (and the app signing key) will be visible to everyone. Continue?", "Le dépôt deviendra public pour que tout le monde puisse télécharger l'app. Le code (et la clé de signature) sera visible par tous. Continuer ?"],
  "سيتم مشاركة رابط التنزيل العام لآخر إصدار.": ["The public download link of the latest release will be shared.", "Le lien de téléchargement public de la dernière version sera partagé."],
  "سيُحذف المشروع من هذا التطبيق فقط، ويبقى المستودع على GitHub.": ["The project is removed from this app only; the repository stays on GitHub.", "Le projet est retiré de cette app uniquement ; le dépôt reste sur GitHub."],
  "غير مربوط": ["Not linked", "Non relié"],
  "فتح GitHub": ["Open GitHub", "Ouvrir GitHub"],
  "فتح المستودع": ["Open repository", "Ouvrir le dépôt"],
  "فشل البناء": ["Build failed", "Échec de la compilation"],
  "فكرة جديدة": ["New idea", "Nouvelle idée"],
  "فكرتك تستحق أن تصبح تطبيقًا": ["Your idea deserves to become an app", "Votre idée mérite de devenir une app"],
  "قد يستغرق البناء عدة دقائق. يمكنك إبقاء التطبيق مفتوحًا.": ["The build may take several minutes. Keep the app open.", "La compilation peut prendre quelques minutes. Gardez l'app ouverte."],
  "قيد البناء": ["Building", "En compilation"],
  "لم يُنشأ المستودع بعد": ["Repository not created yet", "Dépôt pas encore créé"],
  "ماذا تريد أن نبني؟": ["What should we build?", "Que voulez-vous construire ?"],
  "متابعة بالمحفوظ": ["Continue with saved", "Continuer avec l'enregistré"],
  "مثال: أريد تطبيق أذكار فيه أذكار الصباح والمساء ووضع ليلي…": ["Example: I want a daily-reminders app with a night mode…", "Exemple : je veux une app de rappels quotidiens avec mode nuit…"],
  "مثال: أضف الوضع الليلي وغيّر اللون الأساسي إلى الأخضر": ["Example: add night mode and change the main color to green", "Exemple : ajoute le mode nuit et passe la couleur principale au vert"],
  "مرتبط بالتطبيق": ["Linked to the app", "Relié à l'app"],
  "مشاركة APK": ["Share APK", "Partager l'APK"],
  "ملف APK غير موجود. اضغط «تحقق من البناء» لتنزيله.": ["APK file not found. Tap “Check build” to download it.", "Fichier APK introuvable. Touchez « Vérifier la compilation » pour le télécharger."],
  "من GitHub ← Developer settings ← OAuth Apps (فعّل Enable Device Flow). لا حاجة لـ Client Secret.": ["From GitHub → Developer settings → OAuth Apps (enable Device Flow). No Client Secret needed.", "Dans GitHub → Developer settings → OAuth Apps (activez Device Flow). Aucun Client Secret requis."],
  "موافقة واحدة في المتصفح ثم يعود التطبيق تلقائيًا ويحفظ المفتاح دون نسخ. الموديل الافتراضي المجاني: openrouter/free": ["One approval in the browser, then the app returns and saves the key automatically. Default free model: openrouter/free", "Un accord dans le navigateur, puis l'app revient et enregistre la clé. Modèle gratuit par défaut : openrouter/free"],
  "نسخ": ["Copy", "Copier"],
  "نشر": ["Publish", "Publier"],
  "نشر التطبيق": ["Publish app", "Publier l'app"],
  "نفّذ التعديل وابنِ نسخة جديدة": ["Apply change and build a new version", "Appliquer et construire une nouvelle version"],
  "يمكنك نشر التطبيق لاحقًا بضغطة زر": ["You can publish the app later with one tap", "Vous pourrez publier l'app plus tard en un clic"],
  "⚡ ربط سريع / مباشر": ["⚡ Quick / direct linking", "⚡ Liaison rapide / directe"],
  "🌍 عام": ["🌍 Public", "🌍 Public"],
  "🌍 مستودع عام": ["🌍 Public repository", "🌍 Dépôt public"],
  "🔑 ربط عبر مفتاح API": ["🔑 Link with an API key", "🔑 Liaison par clé API"],
  "🔒 خاص": ["🔒 Private", "🔒 Privé"],
  "🔒 مستودع خاص": ["🔒 Private repository", "🔒 Dépôt privé"],
  "تطبيق أذكار الصباح والمساء مع عدّاد تسبيح ووضع ليلي": ["Morning & evening adhkar app with a counter and night mode", "App d'adhkar matin et soir avec compteur et mode nuit"],
  "قائمة مهام يومية مع تصنيفات وتذكير بالمهام المنجزة": ["Daily to-do list with categories and completed-task reminders", "Liste de tâches quotidienne avec catégories et rappels"],
  "حاسبة مصاريف شهرية تحفظ البيانات وتعرض إجمالي كل فئة": ["Monthly expense tracker that saves data and shows totals per category", "Suivi de dépenses mensuelles avec totaux par catégorie"],
  "تطبيق طقس يعرض حالة الجو بمدينتي من خدمة مجانية": ["Weather app showing my city's conditions from a free service", "App météo de ma ville via un service gratuit"],
  "اللغة": ["Language", "Langue"],
  "المظهر": ["Appearance", "Apparence"],
  "الوضع الليلي": ["Dark mode", "Mode sombre"],
  "الوضع النهاري": ["Light mode", "Mode clair"],
  "حسب النظام": ["Follow system", "Selon le système"],
  "الإدارة والتنظيف": ["Management & cleanup", "Gestion et nettoyage"],
  "حذف ملفات APK المحمّلة": ["Delete downloaded APK files", "Supprimer les APK téléchargés"],
  "حذف كل المشاريع من التطبيق": ["Remove all projects from the app", "Retirer tous les projets de l'app"],
  "حذف كل مفاتيح الذكاء الاصطناعي": ["Delete all AI keys", "Supprimer toutes les clés IA"],
  "تم حذف ملفات APK.": ["APK files deleted.", "APK supprimés."],
  "تم حذف كل المشاريع من التطبيق.": ["All projects removed from the app.", "Tous les projets ont été retirés."],
  "تم حذف المفاتيح.": ["Keys deleted.", "Clés supprimées."],
  "هل أنت متأكد؟": ["Are you sure?", "Êtes-vous sûr ?"],
  "سيتم تنفيذ العملية على هذا الجهاز فقط.": ["This only affects this device.", "Cela n'affecte que cet appareil."],
  "تأكيد": ["Confirm", "Confirmer"],
  "حالة الربط": ["Link status", "État des liaisons"],
  "GitHub": ["GitHub", "GitHub"],
  "الذكاء الاصطناعي": ["AI", "IA"],
  "جاهز": ["Ready", "Prêt"],
  "افتح الإعدادات لإكمال الربط": ["Open settings to finish linking", "Ouvrez les réglages pour terminer la liaison"],
  "اربط GitHub والذكاء الاصطناعي أولًا من الإعدادات.": ["Link GitHub and AI first from Settings.", "Reliez d'abord GitHub et l'IA dans les réglages."],
  "ربط GitHub": ["GitHub linking", "Liaison GitHub"],
  "سجّل الدخول بحساب GitHub لبناء التطبيقات ورفعها تلقائيًا": ["Sign in with GitHub to build and upload apps automatically", "Connectez-vous avec GitHub pour compiler et envoyer les apps automatiquement"],
  "العربية": ["Arabic", "Arabe"],
  "English": ["English", "English"],
  "Français": ["French", "Français"],
  "تنظيف": ["Cleanup", "Nettoyage"],
  "ربط المنصات والذكاء الاصطناعي": ["Platforms & AI linking", "Liaison des plateformes et de l'IA"],
  "مفتاح {} غير صالح": ["{} key is invalid", "La clé {} est invalide"],
  "إشعار تجريبي: كل شيء يعمل ✅": ["Test notification: everything works ✅", "Notification de test : tout fonctionne ✅"],
  "اكتمال وأخطاء": ["Completion & errors", "Fin et erreurs"],
  "اكتمل البناء ✅": ["Build complete ✅", "Compilation terminée ✅"],
  "توقف بسبب الرصيد أو حد الاستخدام": ["Stopped: credit or usage limit", "Arrêt : crédit ou limite d'usage"],
  "حالة البناء الجارية": ["Current build status", "État de la compilation en cours"],
  "فشل أو توقف البناء": ["Build failed or stopped", "Compilation échouée ou arrêtée"],
  "قيد التشغيل": ["Running", "En cours"],
  "قيد التشغيل…": ["Running…", "En cours…"],
  "نجاح البناء والأخطاء": ["Build success and errors", "Succès et erreurs de compilation"],
  "هذا إشعار تجريبي داخل التطبيق 🔔": ["This is a test in-app notification 🔔", "Ceci est une notification de test 🔔"],
  "APK جاهز للتثبيت": ["APK ready to install", "APK prêt à installer"],
  "أدخل GitHub Client ID أولًا (من إعدادات «Client ID» أسفل الشاشة) أو استخدم الدخول بالكود.": ["Enter a GitHub Client ID first (field below) or sign in with a token.", "Saisissez d'abord un GitHub Client ID (champ ci-dessous) ou utilisez un jeton."],
  "أضف مفتاح الذكاء الاصطناعي أولًا.": ["Add an AI key first.", "Ajoutez d'abord une clé IA."],
  "استغرق البناء وقتًا طويلًا جدًا.": ["The build took too long.", "La compilation a pris trop de temps."],
  "البناء": ["Build", "Compilation"],
  "التخطيط": ["Planning", "Planification"],
  "التنزيل": ["Download", "Téléchargement"],
  "التوكن غير صالح أو منتهي.": ["The token is invalid or expired.", "Le jeton est invalide ou expiré."],
  "الذكاء الاصطناعي لم يرد.": ["The AI did not respond.", "L'IA n'a pas répondu."],
  "الرصيد غير كافٍ في حساب المزوّد": ["Insufficient credit on the provider account", "Crédit insuffisant sur le compte du fournisseur"],
  "الرفع": ["Upload", "Envoi"],
  "الصق التوكن أولًا.": ["Paste the token first.", "Collez d'abord le jeton."],
  "الصق مفتاح API أولًا.": ["Paste the API key first.", "Collez d'abord la clé API."],
  "الطلب كبير جدًا": ["Request too large", "Requête trop volumineuse"],
  "المستودع": ["Repository", "Dépôt"],
  "المفتاح غير مسموح له بهذا الطلب": ["The key is not allowed for this request", "La clé n'est pas autorisée pour cette requête"],
  "الموديل غير موجود أو غير متاح": ["Model not found or unavailable", "Modèle introuvable ou indisponible"],
  "انتهت صلاحية الكود. أعد المحاولة.": ["The code expired. Try again.", "Le code a expiré. Réessayez."],
  "انتهت صلاحية توكن GitHub. سجّل الدخول من جديد.": ["Your GitHub token expired. Sign in again.", "Votre jeton GitHub a expiré. Reconnectez-vous."],
  "انتهت مهلة الاتصال بالذكاء الاصطناعي.": ["The AI connection timed out.", "Délai dépassé avec l'IA."],
  "انتهت مهلة الاتصال، حاول مرة أخرى.": ["Connection timed out. Try again.", "Délai dépassé. Réessayez."],
  "انتهت مهلة الربط. أعد المحاولة.": ["Linking timed out. Try again.", "Délai de liaison dépassé. Réessayez."],
  "انتهى ربط GitHub. أعد الربط من الإعدادات.": ["GitHub link expired. Re-link from Settings.", "Liaison GitHub expirée. Reliez dans les réglages."],
  "انتهى ربط GitHub. أعد الربط.": ["GitHub link expired. Link again.", "Liaison GitHub expirée. Reliez à nouveau."],
  "تعذّر إنشاء اتصال آمن. تحقق من الإنترنت والتاريخ والوقت.": ["Couldn't establish a secure connection. Check internet, date and time.", "Connexion sécurisée impossible. Vérifiez internet, la date et l'heure."],
  "تعذّر إنشاء المستودع.": ["Couldn't create the repository.", "Impossible de créer le dépôt."],
  "تعذّر تخطيط الملفات. حاول مرة أخرى.": ["Couldn't plan the files. Try again.", "Planification des fichiers impossible. Réessayez."],
  "تعذّر فتح المتصفح.": ["Couldn't open the browser.", "Impossible d'ouvrir le navigateur."],
  "تعذّر قراءة حساب GitHub.": ["Couldn't read the GitHub account.", "Lecture du compte GitHub impossible."],
  "تعذّر قراءة فرع المستودع.": ["Couldn't read the repository branch.", "Lecture de la branche impossible."],
  "تم إلغاء الدخول.": ["Sign-in cancelled.", "Connexion annulée."],
  "تم إلغاء الربط.": ["Linking cancelled.", "Liaison annulée."],
  "تم تجاوز حد الطلبات": ["Rate limit exceeded", "Limite de requêtes dépassée"],
  "تم رفض الطلب من GitHub.": ["The request was denied by GitHub.", "La demande a été refusée par GitHub."],
  "فشل آخر بناء. اضغط «إصلاح تلقائي» ليصلحه الذكاء الاصطناعي.": ["The last build failed. Tap “Auto-fix” to let the AI fix it.", "La dernière compilation a échoué. Touchez « Correction auto » pour que l'IA la corrige."],
  "فشل الاتصال بالذكاء الاصطناعي.": ["Couldn't connect to the AI.", "Connexion à l'IA impossible."],
  "فشل البناء بعد 3 محاولات. اضغط «إصلاح تلقائي» أو عدّل الوصف.": ["The build failed after 3 attempts. Tap “Auto-fix” or edit the description.", "Échec après 3 essais. Touchez « Correction auto » ou modifiez la description."],
  "فشل بدء الدخول.": ["Couldn't start sign-in.", "Impossible de démarrer la connexion."],
  "فعّل «السماح بتثبيت التطبيقات» لـ AppForge من الإعدادات، ثم اضغط تثبيت مرة أخرى.": ["Enable “Install unknown apps” for AppForge in settings, then tap install again.", "Activez « Installer des apps inconnues » pour AppForge dans les réglages puis réessayez."],
  "كتابة الكود": ["Writing code", "Écriture du code"],
  "لا يوجد أي بناء بعد.": ["There is no build yet.", "Aucune compilation pour le moment."],
  "لا يوجد اتصال بالإنترنت أو تعذّر الوصول إلى الخادم.": ["No internet connection or the server is unreachable.", "Pas de connexion internet ou serveur inaccessible."],
  "لم يبدأ البناء. تأكد أن GitHub Actions مفعّل في حسابك.": ["The build didn't start. Make sure GitHub Actions is enabled on your account.", "La compilation n'a pas démarré. Vérifiez que GitHub Actions est activé."],
  "لم يتم العثور على ملف APK في إصدارات المستودع.": ["No APK found in the repository releases.", "Aucun APK dans les versions du dépôt."],
  "لم يتم العثور على ملف APK في الإصدار.": ["No APK found in the release.", "Aucun APK dans la version."],
  "مفتاح الذكاء الاصطناعي غير صالح": ["The AI key is invalid", "La clé IA est invalide"],
  "ملف APK غير موجود على الجهاز. اضغط «تحقق من البناء» لتنزيله.": ["APK file not on this device. Tap “Check build” to download it.", "APK absent de l'appareil. Touchez « Vérifier la compilation »."],
  "ورد رد غير مفهوم من الخادم. حاول مرة أخرى.": ["Unexpected response from the server. Try again.", "Réponse inattendue du serveur. Réessayez."],
  "↻ الرد كان ناقصًا، التوليد على دفعات صغيرة…": ["↻ Response was incomplete, generating in small batches…", "↻ Réponse incomplète, génération par petits lots…"],
  "↻ الطلب كبير، التوليد على دفعات صغيرة…": ["↻ Request too large, generating in small batches…", "↻ Requête trop grande, génération par petits lots…"],
  "⏳ بدأ البناء على GitHub Actions…": ["⏳ Build started on GitHub Actions…", "⏳ Compilation lancée sur GitHub Actions…"],
  "⏳ حد معدل الطلبات، إعادة المحاولة بعد قليل…": ["⏳ Rate limit, retrying shortly…", "⏳ Limite de requêtes, nouvel essai bientôt…"],
  "✂️ الملف طويل، متابعة الكتابة…": ["✂️ Long file, continuing to write…", "✂️ Fichier long, suite de l'écriture…"],
  "✂️ تقليص حجم الطلب وإعادة المحاولة…": ["✂️ Shrinking the request and retrying…", "✂️ Réduction de la requête et nouvel essai…"],
  "✅ هذا هو آخر إصدار.": ["✅ This is the latest version.", "✅ C'est la dernière version."],
  "❌ فشل البناء، جارٍ قراءة سبب الخطأ…": ["❌ Build failed, reading the error…", "❌ Échec, lecture de l'erreur…"],
  "📂 قراءة ملفات التطبيق الحالية…": ["📂 Reading the current app files…", "📂 Lecture des fichiers actuels…"],
  "📥 تنزيل ملف APK…": ["📥 Downloading the APK…", "📥 Téléchargement de l'APK…"],
  "📦 إنشاء مستودع GitHub…": ["📦 Creating the GitHub repository…", "📦 Création du dépôt GitHub…"],
  "🔎 فحص آخر بناء…": ["🔎 Checking the latest build…", "🔎 Vérification de la dernière compilation…"],
  "🔧 الذكاء الاصطناعي يصلح خطأ البناء…": ["🔧 The AI is fixing the build error…", "🔧 L'IA corrige l'erreur de compilation…"],
  "🗂️ المرحلة 1: هيكل المشروع وملفات الإعداد…": ["🗂️ Stage 1: project structure and setup files…", "🗂️ Étape 1 : structure du projet et fichiers de config…"],
  "🧠 الذكاء الاصطناعي يكتب الكود…": ["🧠 The AI is writing the code…", "🧠 L'IA écrit le code…"],
  "1. افتح الموقع الرسمي ({})\n2. أنشئ مفتاح API وانسخه\n3. الصقه هنا واضغط حفظ": ["1. Open the official site ({})\n2. Create an API key and copy it\n3. Paste it here and tap Save", "1. Ouvrez le site officiel ({})\n2. Créez une clé API et copiez-la\n3. Collez-la ici et touchez Enregistrer"],
  "تم الدخول كـ @{}. اختر طريقة الربط وتُحفظ على هاتفك فقط": ["Signed in as @{}. Choose a linking method; keys stay on your phone only", "Connecté en tant que @{}. Choisissez une méthode ; les clés restent sur votre téléphone"],
  "محفوظ على هاتفك: {}": ["Saved on your phone: {}", "Enregistré sur votre téléphone : {}"],
  "جاهز · بناء {}": ["Ready · build {}", "Prêt · build {}"],
  "GitHub: {}\nتأكد أن Device Flow مفعّل في إعدادات تطبيق OAuth.": ["GitHub: {}\nMake sure Device Flow is enabled in the OAuth app settings.", "GitHub : {}\nVérifiez que Device Flow est activé dans l'app OAuth."],
  "التوكن ينقصه صلاحية {}. أنشئ توكنًا بالصلاحيتين repo وworkflow.": ["The token is missing the {} scope. Create a token with both repo and workflow.", "Le jeton n'a pas le droit {}. Créez un jeton avec repo et workflow."],
  "تعذّر التحقق من الحساب ({}).": ["Couldn't verify the account ({}).", "Vérification du compte impossible ({})."],
  "تعذّر الوصول إلى الملف ({}).": ["Couldn't reach the file ({}).", "Fichier inaccessible ({})."],
  "تعذّر فتح المثبّت: {}": ["Couldn't open the installer: {}", "Impossible d'ouvrir l'installateur : {}"],
  "حدث خطأ غير متوقع: {}": ["Unexpected error: {}", "Erreur inattendue : {}"],
  "رد غير مفهوم من {} ({}).": ["Unexpected response from {} ({}).", "Réponse inattendue de {} ({})."],
  "رد غير مفهوم من {}.": ["Unexpected response from {}.", "Réponse inattendue de {}."],
  "رد غير مفهوم من GitHub ({}).": ["Unexpected response from GitHub ({}).", "Réponse inattendue de GitHub ({})."],
  "فشل الربط مع OpenRouter ({}).": ["OpenRouter linking failed ({}).", "Échec de la liaison OpenRouter ({})."],
  "فشل تنزيل الملف ({}).": ["File download failed ({}).", "Échec du téléchargement ({})."],
  "فشل توليد الملف {}. حاول مرة أخرى.": ["Failed to generate the file {}. Try again.", "Échec de génération du fichier {}. Réessayez."],
  "مفتاح {} غير صالح وتم حذفه. أضف مفتاحًا جديدًا.": ["The {} key is invalid and was removed. Add a new key.", "La clé {} est invalide et a été supprimée. Ajoutez-en une."],
  "↪️ انتهت مهلة {} — تجربة بديل…": ["↪️ {} timed out — trying an alternative…", "↪️ {} : délai dépassé — essai d'une alternative…"],
  "↪️ تعذّر {} ({}) — تجربة بديل…": ["↪️ {} failed ({}) — trying an alternative…", "↪️ {} a échoué ({}) — essai d'une alternative…"],
  "✅ التطبيق جاهز (بناء رقم {})": ["✅ App ready (build #{})", "✅ App prête (build n°{})"],
  "⬆️ المرحلة 3: رفع الملفات وملف GitHub Actions ({} ملف)…": ["⬆️ Stage 3: uploading files and the GitHub Actions workflow ({} files)…", "⬆️ Étape 3 : envoi des fichiers et du workflow GitHub Actions ({} fichiers)…"],
  "🧩 كتابة الملف {}/{}: {}": ["🧩 Writing file {}/{}: {}", "🧩 Écriture du fichier {}/{} : {}"],
  "🧱 المرحلة 2: الشاشات والمنطق ({} ملفات)…": ["🧱 Stage 2: screens and logic ({} files)…", "🧱 Étape 2 : écrans et logique ({} fichiers)…"],
  "قيد التشغيل… {}": ["Running… {}", "En cours… {}"],
  "الذكاء الاصطناعي: {}": ["AI: {}", "IA : {}"],
  "الرصيد غير كافٍ في حساب المزوّد: {}": ["Insufficient credit on the provider account: {}", "Crédit insuffisant chez le fournisseur : {}"],
  "تم تجاوز حد الطلبات: {}": ["Rate limit exceeded: {}", "Limite de requêtes dépassée : {}"],
  "مفتاح الذكاء الاصطناعي غير صالح: {}": ["The AI key is invalid: {}", "La clé IA est invalide : {}"],
  "المفتاح غير مسموح له بهذا الطلب: {}": ["The key is not allowed for this request: {}", "La clé n'est pas autorisée pour cette requête : {}"],
  "الموديل غير موجود أو غير متاح: {}": ["Model not found or unavailable: {}", "Modèle introuvable ou indisponible : {}"],
  "الطلب كبير جدًا: {}": ["Request too large: {}", "Requête trop volumineuse : {}"],
  "❌ {}": ["❌ {}", "❌ {}"]
};
