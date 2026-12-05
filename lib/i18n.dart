import 'package:flutter/material.dart' as m;
import 'package:shared_preferences/shared_preferences.dart';

/// اللغة والمظهر (محفوظان محليًا) + ترجمة النصوص العربية تلقائيًا.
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
  "الصق الرابط أو الكود أولًا.": ["Paste the link or the code first.", "Collez d'abord le lien ou le code."],
  "ابدأ الربط من جديد.": ["Start linking again.", "Recommencez la liaison."],
  "تم الربط بنجاح ✅": ["Linked successfully ✅", "Liaison réussie ✅"],
  "يفتح المتصفح، تضغط «Authorize» ثم يعود التطبيق تلقائيًا مربوطًا بالموديل المجاني.": ["Opens the browser; tap “Authorize” and the app returns automatically, linked to the free model.", "Ouvre le navigateur ; appuyez sur « Authorize » et l'app revient automatiquement, reliée au modèle gratuit."],
  "لم يعد التطبيق تلقائيًا؟ الصق الرابط الذي ظهر في المتصفح (أو الكود) هنا ثم اضغط إتمام الربط.": ["Did the app not reopen? Paste the link shown in the browser (or the code) here, then tap Finish linking.", "L'app ne s'est pas rouverte ? Collez ici le lien affiché dans le navigateur (ou le code), puis appuyez sur Terminer la liaison."],
  "الصق المفتاح أو الرابط أو الكود أولًا.": ["Paste the key, link or code first.", "Collez d'abord la clé, le lien ou le code."],
  "لم أجد كود التفويض في الرابط. انسخ الرابط كاملًا أو الصق المفتاح مباشرة.": ["No authorization code found in the link. Copy the full link or paste the key directly.", "Aucun code d'autorisation trouvé dans le lien. Copiez le lien complet ou collez directement la clé."],
  "ابدأ الربط من جديد بالضغط على زر الربط.": ["Start linking again by tapping the link button.", "Recommencez la liaison avec le bouton de liaison."],
  "انتهت مهلة الاتصال. تحقق من الإنترنت وأعد المحاولة.": ["Connection timed out. Check your internet and try again.", "Délai de connexion dépassé. Vérifiez Internet et réessayez."],
  "لا يوجد اتصال بالإنترنت.": ["No internet connection.", "Pas de connexion Internet."],
  "الكود غير صالح أو سبق استخدامه. أعد الربط من جديد، أو الصق مفتاح sk-or-v1-… مباشرة.": ["The code is invalid or already used. Link again, or paste an sk-or-v1-… key directly.", "Le code est invalide ou déjà utilisé. Relancez la liaison ou collez directement une clé sk-or-v1-…."],
  "المفتاح غير صالح أو منتهي.": ["The key is invalid or expired.", "La clé est invalide ou expirée."],
  "طلبات كثيرة. انتظر قليلًا ثم أعد المحاولة.": ["Too many requests. Wait a moment and try again.", "Trop de requêtes. Patientez puis réessayez."],
  "تعذّر التحقق من المفتاح ({}).": ["Could not verify the key ({}).", "Impossible de vérifier la clé ({})."],
  "يمكنك لصق المفتاح (sk-or-v1-...) مباشرة أو لصق رابط/كود التفويض ثم الضغط على إتمام الربط": ["You can paste the key (sk-or-v1-...) directly, or paste the authorization link/code, then tap Finish linking", "Vous pouvez coller directement la clé (sk-or-v1-...) ou le lien/code d'autorisation, puis appuyer sur Terminer la liaison"],
  "أدخل الـ Client ID أو التوكن في الأسفل لإتمام ربط GitHub.": ["Enter the Client ID or a token below to finish linking GitHub.", "Saisissez le Client ID ou un jeton ci-dessous pour terminer la liaison GitHub."],
  "الـ Client ID غير صحيح. انسخه كاملًا من إعدادات GitHub OAuth App.": ["The Client ID is invalid. Copy it fully from the GitHub OAuth App settings.", "Le Client ID est invalide. Copiez-le en entier depuis les réglages de l'OAuth App GitHub."],
  "الصق التوكن أولًا.": ["Paste the token first.", "Collez d'abord le jeton."],
  "التوكن غير صالح أو منتهي.": ["The token is invalid or expired.", "Le jeton est invalide ou expiré."],
  "لم تتم الموافقة بعد. أكمل الخطوات في GitHub ثم اضغط إتمام التحقق.": ["Not approved yet. Finish the steps on GitHub, then tap Verify.", "Pas encore approuvé. Terminez les étapes sur GitHub puis appuyez sur Vérifier."],
  "فتح صفحة التفويض": ["Open authorization page", "Ouvrir la page d'autorisation"],
  "إتمام التحقق": ["Verify", "Vérifier"],
  "أو اربط بتوكن / Client ID يدويًا": ["Or link with a token / Client ID manually", "Ou lier avec un jeton / Client ID manuellement"],
  "لم يُضبط Client ID في هذه النسخة. الصق Client ID الخاص بتطبيق GitHub OAuth (مع تفعيل Device Flow) لتفعيل الربط بضغطة واحدة:": ["No Client ID is set in this build. Paste your GitHub OAuth App Client ID (with Device Flow enabled) to enable one-tap linking:", "Aucun Client ID n'est défini dans cette version. Collez le Client ID de votre OAuth App GitHub (Device Flow activé) pour activer la liaison en un clic :"],
  "حفظ Client ID والمتابعة": ["Save Client ID and continue", "Enregistrer le Client ID et continuer"],
  "أو الصق Personal Access Token (بصلاحيتي repo و workflow) للربط الفوري:": ["Or paste a Personal Access Token (repo and workflow scopes) for instant linking:", "Ou collez un Personal Access Token (portées repo et workflow) pour une liaison immédiate :"],
  "ربط بالتوكن": ["Link with token", "Lier avec le jeton"],
  "إنشاء توكن": ["Create token", "Créer un jeton"],
  "إتمام الربط": ["Finish linking", "Terminer la liaison"],
  "لصق من الحافظة": ["Paste from clipboard", "Coller depuis le presse-papiers"],
  "إعادة فتح المتصفح": ["Reopen browser", "Rouvrir le navigateur"],
  "لا يوجد اتصال بالإنترنت أو تعذّر الوصول إلى الخادم.": ["No internet connection or the server is unreachable.", "Pas de connexion Internet ou serveur inaccessible."],
  "انتهت مهلة الاتصال، حاول مرة أخرى.": ["Connection timed out, try again.", "Délai de connexion dépassé, réessayez."],
  "تعذّر إنشاء اتصال آمن. تحقق من الإنترنت والتاريخ والوقت.": ["Could not create a secure connection. Check internet, date and time.", "Connexion sécurisée impossible. Vérifiez Internet, la date et l'heure."],
  "ورد رد غير مفهوم من الخادم. حاول مرة أخرى.": ["Unexpected response from the server. Try again.", "Réponse inattendue du serveur. Réessayez."],
  "حدث خطأ غير متوقع: {}": ["Unexpected error: {}", "Erreur inattendue : {}"],
  "ربط GitHub غير مُعدّ في هذه النسخة: أنشئ GitHub OAuth App مع تفعيل Device Flow وضع الـ Client ID في متغيّر المستودع GH_CLIENT_ID ثم أعد البناء.": ["GitHub linking is not configured in this build: create a GitHub OAuth App with Device Flow enabled, put its Client ID in the repository variable GH_CLIENT_ID, then rebuild.", "La liaison GitHub n'est pas configurée dans cette version : créez une OAuth App GitHub avec Device Flow activé, placez son Client ID dans la variable de dépôt GH_CLIENT_ID, puis recompilez."],
  "رد غير مفهوم من GitHub ({}).": ["Unexpected response from GitHub ({}).", "Réponse inattendue de GitHub ({})."],
  "فشل بدء الربط.": ["Failed to start linking.", "Échec du démarrage de la liaison."],
  "GitHub: {}\nتأكد أن Device Flow مفعّل في إعدادات تطبيق OAuth.": ["GitHub: {}\nMake sure Device Flow is enabled in the OAuth app settings.", "GitHub : {}\nVérifiez que Device Flow est activé dans les réglages de l'app OAuth."],
  "GitHub: {}": ["GitHub: {}", "GitHub : {}"],
  "تم إلغاء الربط.": ["Linking cancelled.", "Liaison annulée."],
  "انتهت صلاحية الكود. أعد المحاولة.": ["The code expired. Try again.", "Le code a expiré. Réessayez."],
  "تم رفض الطلب من GitHub.": ["The request was denied on GitHub.", "La demande a été refusée sur GitHub."],
  "تعذّر التحقق من حساب GitHub ({}).": ["Could not verify the GitHub account ({}).", "Impossible de vérifier le compte GitHub ({})."],
  "تعذّر قراءة حساب GitHub.": ["Could not read the GitHub account.", "Impossible de lire le compte GitHub."],
  "تعذّر فتح المتصفح.": ["Could not open the browser.", "Impossible d'ouvrir le navigateur."],
  "انتهت مهلة الربط. أعد المحاولة.": ["Linking timed out. Try again.", "Délai de liaison dépassé. Réessayez."],
  "فشل الربط مع OpenRouter ({}).": ["Linking with OpenRouter failed ({}).", "Échec de la liaison avec OpenRouter ({})."],
  "رد غير مفهوم من الذكاء الاصطناعي ({}).": ["Unexpected response from the AI ({}).", "Réponse inattendue de l'IA ({})."],
  "رد غير مفهوم من الذكاء الاصطناعي.": ["Unexpected response from the AI.", "Réponse inattendue de l'IA."],
  "الذكاء الاصطناعي ({}): {}": ["AI ({}): {}", "IA ({}) : {}"],
  "اربط الذكاء الاصطناعي أولًا.": ["Link the AI first.", "Reliez d'abord l'IA."],
  "رد فارغ من الذكاء الاصطناعي.": ["Empty response from the AI.", "Réponse vide de l'IA."],
  "↪️ تعذّر الموديل ({}) — تجربة بديل…": ["↪️ Model ({}) failed — trying another…", "↪️ Modèle ({}) indisponible — essai d'un autre…"],
  "انتهت مهلة الاتصال بالذكاء الاصطناعي.": ["The AI connection timed out.", "Délai de connexion à l'IA dépassé."],
  "↪️ انتهت مهلة الموديل ({}) — تجربة بديل…": ["↪️ Model ({}) timed out — trying another…", "↪️ Délai du modèle ({}) dépassé — essai d'un autre…"],
  "⏳ حد معدل الطلبات المجاني، إعادة المحاولة بعد قليل…": ["⏳ Free rate limit reached, retrying shortly…", "⏳ Limite gratuite atteinte, nouvel essai dans un instant…"],
  "⏳ إعادة المحاولة…": ["⏳ Retrying…", "⏳ Nouvel essai…"],
  "فشل الاتصال بالذكاء الاصطناعي.": ["Failed to reach the AI.", "Échec de connexion à l'IA."],
  "انتهى ربط GitHub. أعد الربط.": ["The GitHub link expired. Link again.", "La liaison GitHub a expiré. Reliez à nouveau."],
  "تعذّر قراءة فرع المستودع.": ["Could not read the repository branch.", "Impossible de lire la branche du dépôt."],
  "تعذّر الوصول إلى الملف ({}).": ["Could not reach the file ({}).", "Fichier inaccessible ({})."],
  "فشل تنزيل الملف ({}).": ["File download failed ({}).", "Échec du téléchargement ({})."],
  "المستودع": ["Repository", "Dépôt"],
  "التخطيط": ["Planning", "Plan"],
  "الكود": ["Code", "Code"],
  "الرفع": ["Upload", "Envoi"],
  "البناء": ["Build", "Build"],
  "التنزيل": ["Download", "Téléchargement"],
  "اربط الذكاء الاصطناعي وGitHub أولًا.": ["Link the AI and GitHub first.", "Reliez d'abord l'IA et GitHub."],
  "📤 رفع الملفات إلى GitHub…": ["📤 Uploading files to GitHub…", "📤 Envoi des fichiers vers GitHub…"],
  "⏳ بدأ البناء على GitHub Actions…": ["⏳ Build started on GitHub Actions…", "⏳ Build lancé sur GitHub Actions…"],
  "APK جاهز للتثبيت": ["APK ready to install", "APK prêt à installer"],
  "❌ فشل البناء، جارٍ قراءة سبب الخطأ…": ["❌ Build failed, reading the error…", "❌ Échec du build, lecture de l'erreur…"],
  "فشل البناء بعد 3 محاولات. اضغط «إصلاح تلقائي» أو عدّل الوصف.": ["Build failed after 3 attempts. Tap “Auto-fix” or edit the description.", "Échec après 3 essais. Appuyez sur « Correction auto » ou modifiez la description."],
  "📦 إنشاء مستودع GitHub…": ["📦 Creating the GitHub repository…", "📦 Création du dépôt GitHub…"],
  "✂️ استكمال الملف (جزء {})…": ["✂️ Continuing the file (part {})…", "✂️ Suite du fichier (partie {})…"],
  "📖 قراءة الكود الحالي…": ["📖 Reading the current code…", "📖 Lecture du code actuel…"],
  "🧭 تحليل الفكرة والتخطيط…": ["🧭 Analyzing the idea and planning…", "🧭 Analyse de l'idée et planification…"],
  "🧱 كتابة الهيكل (1/3)…": ["🧱 Writing the structure (1/3)…", "🧱 Écriture de la structure (1/3)…"],
  "⚙️ كتابة المنطق (2/3)…": ["⚙️ Writing the logic (2/3)…", "⚙️ Écriture de la logique (2/3)…"],
  "🎨 كتابة التصميم (3/3)…": ["🎨 Writing the design (3/3)…", "🎨 Écriture du design (3/3)…"],
  "🔧 إعادة تجهيز ملفات البناء…": ["🔧 Regenerating build files…", "🔧 Régénération des fichiers de build…"],
  "🔧 إصلاح {}…": ["🔧 Fixing {}…", "🔧 Correction de {}…"],
  "⚙️ {}": ["⚙️ {}", "⚙️ {}"],
  "لم يبدأ البناء. تأكد أن GitHub Actions مفعّل في حسابك.": ["The build did not start. Make sure GitHub Actions is enabled on your account.", "Le build n'a pas démarré. Vérifiez que GitHub Actions est activé sur votre compte."],
  "استغرق البناء وقتًا طويلًا جدًا.": ["The build took too long.", "Le build a pris trop de temps."],
  "📥 تنزيل ملف APK…": ["📥 Downloading the APK…", "📥 Téléchargement de l'APK…"],
  "لم يتم العثور على ملف APK في إصدارات المستودع.": ["No APK found in the repository releases.", "Aucun APK trouvé dans les versions du dépôt."],
  "لم يتم العثور على ملف APK في الإصدار.": ["No APK found in the release.", "Aucun APK trouvé dans la version."],
  "✅ التطبيق جاهز (بناء رقم {})": ["✅ App ready (build #{})", "✅ App prête (build n° {})"],
  "ملف APK غير موجود على الجهاز. اضغط «تحقق من البناء» لتنزيله.": ["The APK is not on the device. Tap “Check build” to download it.", "L'APK n'est pas sur l'appareil. Appuyez sur « Vérifier la compilation »."],
  "فعّل «السماح بتثبيت التطبيقات» لـ AppForge من الإعدادات، ثم اضغط تثبيت مرة أخرى.": ["Enable “Install unknown apps” for AppForge in settings, then tap install again.", "Activez « Installer des apps inconnues » pour AppForge dans les réglages, puis réessayez."],
  "تعذّر فتح المثبّت: {}": ["Could not open the installer: {}", "Impossible d'ouvrir l'installateur : {}"],
  "لا يوجد بناء في المستودع بعد.": ["There is no build in the repository yet.", "Aucun build dans le dépôt pour l'instant."],
  "فشل البناء. اضغط «إصلاح تلقائي».": ["Build failed. Tap “Auto-fix”.", "Échec du build. Appuyez sur « Correction auto »."],
  "قيد التشغيل": ["Running", "En cours"],
  "اكتمال وأخطاء": ["Completion and errors", "Fin et erreurs"],
  "حالة البناء الجارية": ["Current build status", "État du build en cours"],
  "نجاح البناء والأخطاء": ["Build success and errors", "Succès du build et erreurs"],
  "قيد التشغيل…": ["Running…", "En cours…"],
  "اكتمل البناء ✅": ["Build complete ✅", "Build terminé ✅"],
  "توقف بسبب الرصيد أو حد الاستخدام": ["Stopped due to credit or usage limit", "Arrêt : crédit ou limite d'usage"],
  "فشل أو توقف البناء": ["Build failed or stopped", "Build échoué ou arrêté"],
  "هذا إشعار تجريبي داخل التطبيق 🔔": ["This is an in-app test notification 🔔", "Ceci est une notification de test 🔔"],
  "إشعار تجريبي: كل شيء يعمل ✅": ["Test notification: everything works ✅", "Notification de test : tout fonctionne ✅"],
  "تم الربط ✓": ["Linked ✓", "Relié ✓"],
  "بانتظار موافقتك...": ["Waiting for your approval...", "En attente de votre accord..."],
  "موافق": ["Approve", "D'accord"],
  "اربط حسابيك بضغطة «موافق» واحدة، دون نسخ أي مفتاح.": ["Link both accounts with one “Approve” tap, no keys to copy.", "Reliez vos deux comptes en un clic « D'accord », sans copier de clé."],
  "ربط الذكاء الاصطناعي بضغطة واحدة": ["Link the AI with one tap", "Relier l'IA en un clic"],
  "يفتح المتصفح، تضغط «Authorize» ثم ترجع إلى التطبيق مربوطًا بالموديل المجاني.": ["Opens the browser; tap “Authorize”, then return to the app linked to the free model.", "Ouvre le navigateur ; appuyez sur « Authorize » puis revenez, relié au modèle gratuit."],
  "ربط GitHub بضغطة واحدة": ["Link GitHub with one tap", "Relier GitHub en un clic"],
  "يُنسخ الكود تلقائيًا ويفتح github.com/login/device، تضغط موافق فقط.": ["The code is copied automatically and github.com/login/device opens; just tap approve.", "Le code est copié automatiquement et github.com/login/device s'ouvre ; appuyez sur approuver."],
  "اكتب هذا الكود في صفحة GitHub": ["Enter this code on the GitHub page", "Saisissez ce code sur la page GitHub"],
  "تم نسخه تلقائيًا. بعد الموافقة ستعود هنا تلقائيًا.": ["Copied automatically. After approval you will return here automatically.", "Copié automatiquement. Après approbation, vous reviendrez ici automatiquement."],
  "نسخ الكود": ["Copy code", "Copier le code"],
  "فتح GitHub": ["Open GitHub", "Ouvrir GitHub"],
  "إلغاء": ["Cancel", "Annuler"],
  "لعبة قفز ثنائية الأبعاد بفيزياء وأصوات و5 مراحل": ["2D jumping game with physics, sounds and 5 levels", "Jeu de saut 2D avec physique, sons et 5 niveaux"],
  "تطبيق أذكار الصباح والمساء مع عدّاد": ["Morning and evening remembrance app with a counter", "App de rappels du matin et du soir avec compteur"],
  "تطبيق أشعار مع المفضلة والبحث": ["Poetry app with favorites and search", "App de poèmes avec favoris et recherche"],
  "تطبيق أدوات: حاسبة ومحوّل وحدات ومؤقّت": ["Tools app: calculator, unit converter and timer", "App d'outils : calculatrice, convertisseur d'unités et minuteur"],
  "اكتب فكرتك بتفصيل أكثر قليلًا.": ["Please describe your idea in a bit more detail.", "Décrivez votre idée avec un peu plus de détails."],
  "حذف المشروع؟": ["Delete the project?", "Supprimer le projet ?"],
  "سيُحذف المشروع من هذا التطبيق فقط، ويبقى المستودع على GitHub.": ["The project is removed from this app only; the repository stays on GitHub.", "Le projet est retiré de l'app uniquement ; le dépôt reste sur GitHub."],
  "حذف": ["Delete", "Supprimer"],
  "جاهز ✓": ["Ready ✓", "Prêt ✓"],
  "قيد البناء": ["Building", "En compilation"],
  "فشل البناء": ["Build failed", "Échec du build"],
  "جديد": ["New", "Nouveau"],
  "الإعدادات": ["Settings", "Réglages"],
  "ماذا تريد أن نبني؟": ["What should we build?", "Que voulez-vous construire ?"],
  "اكتب فكرتك: تطبيق أدوات، شعر، تواصل، أو لعبة تفاعلية بفيزياء وأصوات ومراحل.": ["Write your idea: a tools app, poetry, social app, or an interactive game with physics, sounds and levels.", "Décrivez votre idée : outils, poésie, communication ou jeu interactif avec physique, sons et niveaux."],
  "اشرح الفكرة بأي تفاصيل تحب: الميزات، الألوان، اللغة…": ["Describe the idea in any detail: features, colors, language…", "Décrivez l'idée avec les détails voulus : fonctions, couleurs, langue…"],
  "اصنع التطبيق الآن": ["Build the app now", "Créer l'app maintenant"],
  "مشاريعي": ["My projects", "Mes projets"],
  "اكتب التعديل المطلوب.": ["Write the change you want.", "Écrivez la modification souhaitée."],
  "قد يستغرق البناء عدة دقائق. يمكنك إبقاء التطبيق مفتوحًا.": ["The build may take several minutes. Keep the app open.", "Le build peut prendre quelques minutes. Gardez l'app ouverte."],
  "سجل العمل": ["Activity log", "Journal d'activité"],
  "تم نسخ سجل الخطأ.": ["Error log copied.", "Journal d'erreur copié."],
  "نسخ سجل الخطأ": ["Copy error log", "Copier le journal d'erreur"],
  "تحميل وتثبيت التطبيق (APK)": ["Download & install app (APK)", "Télécharger et installer l'app (APK)"],
  "إصلاح تلقائي": ["Auto-fix", "Correction auto"],
  "تحقق من البناء": ["Check build", "Vérifier la compilation"],
  "فتح المستودع": ["Open repository", "Ouvrir le dépôt"],
  "عدّل التطبيق": ["Edit the app", "Modifier l'app"],
  "مثال: أضف الوضع الليلي وغيّر اللون الأساسي إلى الأخضر": ["Example: add night mode and change the main color to green", "Exemple : ajoutez le mode nuit et passez la couleur principale au vert"],
  "تعديل التطبيق": ["Apply changes", "Appliquer les changements"],
  "اللغة": ["Language", "Langue"],
  "الوضع الليلي": ["Night mode", "Mode nuit"],
  "تفعيل الإشعارات": ["Enable notifications", "Activer les notifications"],
  "تنبيهك عند بدء البناء ونجاحه وعند الأخطاء أو نفاد الرصيد/الحد.": ["Get alerts when a build starts, succeeds, fails, or hits a credit/usage limit.", "Alertes au début, au succès, aux erreurs ou en cas de limite de crédit/usage."],
  "اختبار إشعار": ["Test notification", "Tester une notification"],
  "إشعارات النظام معطّلة. فعّلها لـ AppForge من إعدادات أندرويد.": ["System notifications are disabled. Enable them for AppForge in Android settings.", "Les notifications système sont désactivées. Activez-les pour AppForge dans les réglages Android."],
  "الذكاء الاصطناعي (OpenRouter مجاني)": ["AI (OpenRouter, free)", "IA (OpenRouter, gratuit)"],
  "غير مربوط": ["Not linked", "Non relié"],
  "فك الربط": ["Unlink", "Délier"],
  "حساب GitHub": ["GitHub account", "Compte GitHub"],
  "تم الربط ✓ · {}": ["Linked ✓ · {}", "Relié ✓ · {}"],
};
