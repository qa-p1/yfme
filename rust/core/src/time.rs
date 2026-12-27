//! Days, time zones, and reading a time out of a sentence: "dentist tomorrow at half nine".
use crate::log::DAY;
use serde::{Deserialize, Serialize};

pub const MONTHS: [&str; 12] = [
    "january",
    "february",
    "march",
    "april",
    "may",
    "june",
    "july",
    "august",
    "september",
    "october",
    "november",
    "december",
];

/// Days since 1970-01-01 of a date. From Howard Hinnant's public domain algorithms.
pub fn days_from_civil(y: i64, m: i64, d: i64) -> i64 {
    let y = if m <= 2 { y - 1 } else { y };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    era * 146097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719468
}

/// Year, month, day of days since 1970-01-01.
pub fn civil(days: i64) -> (i64, u32, u32) {
    let z = days + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    (
        yoe + era * 400 + if m <= 2 { 1 } else { 0 },
        m as u32,
        (doy - (153 * mp + 2) / 5 + 1) as u32,
    )
}

pub fn day_name(days: i64) -> String {
    let (y, m, d) = civil(days);
    format!("{y:04}-{m:02}-{d:02}")
}

pub fn month_days(y: i64, m: i64) -> i64 {
    let (ny, nm) = if m == 12 { (y + 1, 1) } else { (y, m + 1) };
    days_from_civil(ny, nm, 1) - days_from_civil(y, m, 1)
}

/// The time zone, as the app hands it over: from when on which offset holds, in minutes east of
/// Greenwich, oldest first. So the core needs no time zone data of its own.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub struct Zone(pub Vec<(u64, i32)>);

impl Zone {
    pub fn fixed(minutes: i32) -> Zone {
        Zone(vec![(0, minutes)])
    }
    pub fn offset(&self, ms: u64) -> i64 {
        let o = self
            .0
            .iter()
            .rev()
            .find(|(from, _)| *from <= ms)
            .or(self.0.first())
            .map(|x| x.1)
            .unwrap_or(0);
        o as i64 * 60_000
    }
    /// Milliseconds on the wall clock.
    pub fn local(&self, ms: u64) -> i64 {
        ms as i64 + self.offset(ms)
    }
    /// The moment the wall clock shows `local`. A time the clocks skip in spring becomes the time as far
    /// after the jump; one that comes twice in autumn is the first of the two.
    pub fn utc(&self, local: i64) -> u64 {
        let tries: Vec<i64> = {
            let mut o: Vec<i64> = self.0.iter().map(|x| x.1 as i64 * 60_000).collect();
            if o.is_empty() {
                o.push(0);
            }
            o.sort_unstable();
            o.dedup();
            o
        };
        let mut fits: Vec<i64> = tries
            .iter()
            .map(|o| local - o)
            .filter(|u| *u >= 0 && self.offset(*u as u64) == local - u)
            .collect();
        fits.sort_unstable();
        if let Some(u) = fits.first() {
            return *u as u64;
        }
        // Skipped: read it with the offset from before the jump.
        let before = self.offset((local - 6 * 3_600_000).max(0) as u64);
        (local - before).max(0) as u64
    }
    /// The same wall clock time `days` later.
    pub fn plus_days(&self, ms: u64, days: i64) -> u64 {
        self.utc(self.local(ms) + days * DAY as i64)
    }
}

/// Monday is 0.
pub fn weekday(days: i64) -> i64 {
    (days + 3).rem_euclid(7)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Lang {
    #[default]
    En,
    De,
    Es,
    Fr,
    Pt,
    It,
    Hi,
}

impl Lang {
    pub fn from_code(code: &str) -> Lang {
        match code.get(..2).unwrap_or("").to_lowercase().as_str() {
            "de" => Lang::De,
            "es" => Lang::Es,
            "fr" => Lang::Fr,
            "pt" => Lang::Pt,
            "it" => Lang::It,
            "hi" => Lang::Hi,
            _ => Lang::En,
        }
    }
}

/// Which language and habits the person's device has.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Habits {
    pub lang: Lang,
    /// 3/12 is the 12th of March.
    pub month_first: bool,
    /// The week starts on Sunday there.
    pub sunday: bool,
}

/// Countries whose calendars start on Sunday, from the Unicode CLDR, as in `lib/find/days.dart`.
const SUNDAY: &str =
    "AG AS BD BR BS BT BW BZ CA CO DM DO ET GT GU HK HN ID IL IN JM JP KE KH KR LA MH MM MO MT MX MZ NI NP \
                      PA PE PH PK PR PT PY SA SG SV TH TT TW UM US VE VI WS YE ZA ZW";

impl Habits {
    /// From a locale like `en_US`.
    pub fn of(locale: &str) -> Habits {
        // Linux adds the letters: `en_US.UTF-8`.
        let plain = locale.split(['.', '@']).next().unwrap_or("");
        let region = plain
            .split(['_', '-'])
            .skip(1)
            .last()
            .unwrap_or("")
            .to_uppercase();
        Habits {
            lang: Lang::from_code(locale),
            month_first: region == "US" || region == "PH",
            sunday: SUNDAY.split_whitespace().any(|c| c == region),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct When {
    pub at: u64,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub every: Option<String>,
    /// What is left of the sentence without the time.
    pub text: String,
    /// The part that was read as a time.
    pub took: String,
    /// False when it could have been meant otherwise.
    pub sure: bool,
    /// False when only a day was named: the hour is a guess.
    pub timed: bool,
}

#[derive(Clone, Copy, Debug, PartialEq)]
enum T {
    Day(i64),
    Wd(i64),
    Mon(i64),
    Next,
    This,
    Every,
    In,
    At,
    /// Minutes in it, or months for the last two.
    Min,
    Hour,
    Days,
    Week,
    Month,
    Year,
    Half,
    Quarter,
    Past,
    To,
    /// A part of the day: the hour it stands for, and from which hour on it is meant.
    Part(i64),
    Noon,
    Midnight,
    Workdays,
    Weekend,
    Often(&'static str),
    Num(i64),
    /// A place in a row: "first". Only a month makes a day of it.
    Nth(i64),
    Clock(i64, i64),
    Date(i64, i64, Option<i64>),
    Am,
    Pm,
    Oclock,
    And,
    A,
    Fill,
    /// Hindi: half more, a quarter more, a quarter less than the hour that follows.
    HalfPlus,
    QuarterPlus,
    QuarterLess,
    Word,
}

type Dict = &'static [(&'static str, T)];

const EN: Dict = &[
    ("the day after tomorrow", T::Day(2)),
    ("day after tomorrow", T::Day(2)),
    ("tomorrow", T::Day(1)),
    ("tmrw", T::Day(1)),
    ("today", T::Day(0)),
    ("tonight", T::Part(20)),
    ("this morning", T::Part(9)),
    ("in the morning", T::Part(9)),
    ("morning", T::Part(9)),
    ("in the afternoon", T::Part(15)),
    ("this afternoon", T::Part(15)),
    ("afternoon", T::Part(15)),
    ("in the evening", T::Part(19)),
    ("this evening", T::Part(19)),
    ("evening", T::Part(19)),
    ("at night", T::Part(21)),
    ("night", T::Part(21)),
    ("at noon", T::Noon),
    ("noon", T::Noon),
    ("midday", T::Noon),
    ("at midnight", T::Midnight),
    ("midnight", T::Midnight),
    ("monday", T::Wd(0)),
    ("tuesday", T::Wd(1)),
    ("wednesday", T::Wd(2)),
    ("thursday", T::Wd(3)),
    ("friday", T::Wd(4)),
    ("saturday", T::Wd(5)),
    ("sunday", T::Wd(6)),
    ("mon", T::Wd(0)),
    ("tue", T::Wd(1)),
    ("tues", T::Wd(1)),
    ("wed", T::Wd(2)),
    ("thu", T::Wd(3)),
    ("thurs", T::Wd(3)),
    ("fri", T::Wd(4)),
    ("sat", T::Wd(5)),
    ("sun", T::Wd(6)),
    ("mondays", T::Wd(0)),
    ("tuesdays", T::Wd(1)),
    ("wednesdays", T::Wd(2)),
    ("thursdays", T::Wd(3)),
    ("fridays", T::Wd(4)),
    ("saturdays", T::Wd(5)),
    ("sundays", T::Wd(6)),
    ("january", T::Mon(1)),
    ("february", T::Mon(2)),
    ("march", T::Mon(3)),
    ("april", T::Mon(4)),
    ("may", T::Mon(5)),
    ("june", T::Mon(6)),
    ("july", T::Mon(7)),
    ("august", T::Mon(8)),
    ("september", T::Mon(9)),
    ("october", T::Mon(10)),
    ("november", T::Mon(11)),
    ("december", T::Mon(12)),
    ("jan", T::Mon(1)),
    ("feb", T::Mon(2)),
    ("mar", T::Mon(3)),
    ("apr", T::Mon(4)),
    ("jun", T::Mon(6)),
    ("jul", T::Mon(7)),
    ("aug", T::Mon(8)),
    ("sep", T::Mon(9)),
    ("sept", T::Mon(9)),
    ("oct", T::Mon(10)),
    ("nov", T::Mon(11)),
    ("dec", T::Mon(12)),
    ("every weekday", T::Workdays),
    ("on weekdays", T::Workdays),
    ("weekdays", T::Workdays),
    ("every day", T::Often("day")),
    ("daily", T::Often("day")),
    ("every week", T::Often("week")),
    ("weekly", T::Often("week")),
    ("every month", T::Often("month")),
    ("monthly", T::Often("month")),
    ("every year", T::Often("year")),
    ("yearly", T::Often("year")),
    ("every", T::Every),
    ("each", T::Every),
    ("at the weekend", T::Weekend),
    ("on the weekend", T::Weekend),
    ("this weekend", T::Weekend),
    ("weekend", T::Weekend),
    ("next", T::Next),
    ("this", T::This),
    ("coming", T::This),
    ("in", T::In),
    ("at", T::At),
    ("by", T::At),
    ("around", T::At),
    ("on", T::Fill),
    ("the", T::Fill),
    ("of", T::Fill),
    ("o'clock", T::Oclock),
    ("oclock", T::Oclock),
    ("am", T::Am),
    ("a.m.", T::Am),
    ("pm", T::Pm),
    ("p.m.", T::Pm),
    ("minutes", T::Min),
    ("minute", T::Min),
    ("mins", T::Min),
    ("min", T::Min),
    ("hours", T::Hour),
    ("hour", T::Hour),
    ("hrs", T::Hour),
    ("hr", T::Hour),
    ("days", T::Days),
    ("day", T::Days),
    ("weeks", T::Week),
    ("week", T::Week),
    ("months", T::Month),
    ("month", T::Month),
    ("years", T::Year),
    ("year", T::Year),
    ("half an", T::Half),
    ("half", T::Half),
    ("a quarter", T::Quarter),
    ("quarter", T::Quarter),
    ("past", T::Past),
    ("after", T::Past),
    ("to", T::To),
    ("till", T::To),
    ("an", T::A),
    ("a", T::A),
    ("and", T::And),
    ("one", T::Num(1)),
    ("two", T::Num(2)),
    ("three", T::Num(3)),
    ("four", T::Num(4)),
    ("five", T::Num(5)),
    ("six", T::Num(6)),
    ("seven", T::Num(7)),
    ("eight", T::Num(8)),
    ("nine", T::Num(9)),
    ("ten", T::Num(10)),
    ("eleven", T::Num(11)),
    ("twelve", T::Num(12)),
    ("thirteen", T::Num(13)),
    ("fourteen", T::Num(14)),
    ("fifteen", T::Num(15)),
    ("sixteen", T::Num(16)),
    ("seventeen", T::Num(17)),
    ("eighteen", T::Num(18)),
    ("nineteen", T::Num(19)),
    ("twenty", T::Num(20)),
    ("thirty", T::Num(30)),
    ("forty", T::Num(40)),
    ("forty-five", T::Num(45)),
    ("fifty", T::Num(50)),
    ("first", T::Nth(1)),
    ("second", T::Nth(2)),
    ("third", T::Nth(3)),
    ("fourth", T::Nth(4)),
    ("fifth", T::Nth(5)),
    ("sixth", T::Nth(6)),
    ("seventh", T::Nth(7)),
    ("eighth", T::Nth(8)),
    ("ninth", T::Nth(9)),
    ("tenth", T::Nth(10)),
    ("eleventh", T::Nth(11)),
    ("twelfth", T::Nth(12)),
    ("thirteenth", T::Nth(13)),
    ("fourteenth", T::Nth(14)),
    ("fifteenth", T::Nth(15)),
    ("sixteenth", T::Nth(16)),
    ("seventeenth", T::Nth(17)),
    ("eighteenth", T::Nth(18)),
    ("nineteenth", T::Nth(19)),
    ("twentieth", T::Nth(20)),
    ("thirtieth", T::Nth(30)),
];

/// What makes somebody get up is in the morning, unless they say more.
const WAKING: &[&str] = &[
    " wake ",
    " get up ",
    " aufstehen",
    " wecken",
    " weck mich",
    " despert",
    " levantar",
    " réveil",
    " me lever",
    " acordar",
    " svegli",
];
const ALARM: &[&str] = &["alarm ", "wecker ", "sveglia "];
const DE: Dict = &[
    ("übermorgen", T::Day(2)),
    ("morgen früh", T::Day(1)),
    ("morgen", T::Day(1)),
    ("heute abend", T::Part(19)),
    ("heute nacht", T::Part(21)),
    ("heute", T::Day(0)),
    ("früh", T::Part(9)),
    ("vormittags", T::Part(10)),
    ("vormittag", T::Part(10)),
    ("mittags", T::Noon),
    ("mittag", T::Noon),
    ("nachmittags", T::Part(15)),
    ("nachmittag", T::Part(15)),
    ("am abend", T::Part(19)),
    ("abends", T::Part(19)),
    ("abend", T::Part(19)),
    ("nachts", T::Part(21)),
    ("mitternacht", T::Midnight),
    ("montag", T::Wd(0)),
    ("dienstag", T::Wd(1)),
    ("mittwoch", T::Wd(2)),
    ("donnerstag", T::Wd(3)),
    ("freitag", T::Wd(4)),
    ("samstag", T::Wd(5)),
    ("sonnabend", T::Wd(5)),
    ("sonntag", T::Wd(6)),
    ("montags", T::Wd(0)),
    ("dienstags", T::Wd(1)),
    ("mittwochs", T::Wd(2)),
    ("donnerstags", T::Wd(3)),
    ("freitags", T::Wd(4)),
    ("samstags", T::Wd(5)),
    ("sonntags", T::Wd(6)),
    ("januar", T::Mon(1)),
    ("februar", T::Mon(2)),
    ("märz", T::Mon(3)),
    ("april", T::Mon(4)),
    ("mai", T::Mon(5)),
    ("juni", T::Mon(6)),
    ("juli", T::Mon(7)),
    ("august", T::Mon(8)),
    ("september", T::Mon(9)),
    ("oktober", T::Mon(10)),
    ("november", T::Mon(11)),
    ("dezember", T::Mon(12)),
    ("jeden werktag", T::Workdays),
    ("werktags", T::Workdays),
    ("jeden tag", T::Often("day")),
    ("täglich", T::Often("day")),
    ("jede woche", T::Often("week")),
    ("wöchentlich", T::Often("week")),
    ("jeden monat", T::Often("month")),
    ("monatlich", T::Often("month")),
    ("jedes jahr", T::Often("year")),
    ("jährlich", T::Often("year")),
    ("jeden", T::Every),
    ("jede", T::Every),
    ("am wochenende", T::Weekend),
    ("wochenende", T::Weekend),
    ("nächsten", T::Next),
    ("nächste", T::Next),
    ("nächstes", T::Next),
    ("nächster", T::Next),
    ("diesen", T::This),
    ("diese", T::This),
    ("kommenden", T::This),
    ("in", T::In),
    ("um", T::At),
    ("gegen", T::At),
    ("am", T::Fill),
    ("den", T::Fill),
    ("uhr", T::Oclock),
    ("minuten", T::Min),
    ("minute", T::Min),
    ("stunden", T::Hour),
    ("stunde", T::Hour),
    ("tagen", T::Days),
    ("tage", T::Days),
    ("tag", T::Days),
    ("wochen", T::Week),
    ("woche", T::Week),
    ("monaten", T::Month),
    ("monat", T::Month),
    ("jahren", T::Year),
    ("jahr", T::Year),
    ("einer halben", T::Half),
    ("halb", T::Half),
    ("viertel", T::Quarter),
    ("nach", T::Past),
    ("vor", T::To),
    ("einer", T::A),
    ("einem", T::A),
    ("eine", T::A),
    ("und", T::And),
    ("ein", T::Num(1)),
    ("eins", T::Num(1)),
    ("zwei", T::Num(2)),
    ("drei", T::Num(3)),
    ("vier", T::Num(4)),
    ("fünf", T::Num(5)),
    ("sechs", T::Num(6)),
    ("sieben", T::Num(7)),
    ("acht", T::Num(8)),
    ("neun", T::Num(9)),
    ("zehn", T::Num(10)),
    ("elf", T::Num(11)),
    ("zwölf", T::Num(12)),
    ("fünfzehn", T::Num(15)),
    ("zwanzig", T::Num(20)),
    ("dreißig", T::Num(30)),
];
const ES: Dict = &[
    ("pasado mañana", T::Day(2)),
    ("de la mañana", T::Am),
    ("por la mañana", T::Part(9)),
    ("mañana", T::Day(1)),
    ("hoy", T::Day(0)),
    ("esta noche", T::Part(21)),
    ("de la tarde", T::Pm),
    ("de la noche", T::Pm),
    ("por la tarde", T::Part(17)),
    ("esta tarde", T::Part(17)),
    ("por la noche", T::Part(21)),
    ("al mediodía", T::Noon),
    ("mediodía", T::Noon),
    ("a medianoche", T::Midnight),
    ("medianoche", T::Midnight),
    ("lunes", T::Wd(0)),
    ("martes", T::Wd(1)),
    ("miércoles", T::Wd(2)),
    ("jueves", T::Wd(3)),
    ("viernes", T::Wd(4)),
    ("sábado", T::Wd(5)),
    ("domingo", T::Wd(6)),
    ("enero", T::Mon(1)),
    ("febrero", T::Mon(2)),
    ("marzo", T::Mon(3)),
    ("abril", T::Mon(4)),
    ("mayo", T::Mon(5)),
    ("junio", T::Mon(6)),
    ("julio", T::Mon(7)),
    ("agosto", T::Mon(8)),
    ("septiembre", T::Mon(9)),
    ("octubre", T::Mon(10)),
    ("noviembre", T::Mon(11)),
    ("diciembre", T::Mon(12)),
    ("entre semana", T::Workdays),
    ("todos los días", T::Often("day")),
    ("cada día", T::Often("day")),
    ("cada semana", T::Often("week")),
    ("cada mes", T::Often("month")),
    ("cada año", T::Often("year")),
    ("todos los", T::Every),
    ("cada", T::Every),
    ("el fin de semana", T::Weekend),
    ("fin de semana", T::Weekend),
    ("próximo", T::Next),
    ("próxima", T::Next),
    ("que viene", T::Fill),
    ("este", T::This),
    ("esta", T::This),
    ("dentro de", T::In),
    ("en", T::In),
    ("a las", T::At),
    ("a la", T::At),
    ("el", T::Fill),
    ("de", T::Fill),
    ("la", T::Fill),
    ("minutos", T::Min),
    ("minuto", T::Min),
    ("horas", T::Hour),
    ("hora", T::Hour),
    ("días", T::Days),
    ("día", T::Days),
    ("semanas", T::Week),
    ("semana", T::Week),
    ("meses", T::Month),
    ("mes", T::Month),
    ("años", T::Year),
    ("año", T::Year),
    ("media", T::Half),
    ("cuarto", T::Quarter),
    ("y", T::And),
    ("menos", T::To),
    ("una", T::Num(1)),
    ("un", T::Num(1)),
    ("dos", T::Num(2)),
    ("tres", T::Num(3)),
    ("cuatro", T::Num(4)),
    ("cinco", T::Num(5)),
    ("seis", T::Num(6)),
    ("siete", T::Num(7)),
    ("ocho", T::Num(8)),
    ("nueve", T::Num(9)),
    ("diez", T::Num(10)),
    ("once", T::Num(11)),
    ("doce", T::Num(12)),
    ("quince", T::Num(15)),
    ("veinte", T::Num(20)),
    ("treinta", T::Num(30)),
];
const FR: Dict = &[
    ("après-demain", T::Day(2)),
    ("après demain", T::Day(2)),
    ("demain", T::Day(1)),
    ("aujourd'hui", T::Day(0)),
    ("ce soir", T::Part(20)),
    ("du matin", T::Am),
    ("ce matin", T::Part(9)),
    ("matin", T::Part(9)),
    ("de l'après-midi", T::Pm),
    ("cet après-midi", T::Part(15)),
    ("après-midi", T::Part(15)),
    ("du soir", T::Pm),
    ("soir", T::Part(19)),
    ("à midi", T::Noon),
    ("midi", T::Noon),
    ("à minuit", T::Midnight),
    ("minuit", T::Midnight),
    ("lundi", T::Wd(0)),
    ("mardi", T::Wd(1)),
    ("mercredi", T::Wd(2)),
    ("jeudi", T::Wd(3)),
    ("vendredi", T::Wd(4)),
    ("samedi", T::Wd(5)),
    ("dimanche", T::Wd(6)),
    ("janvier", T::Mon(1)),
    ("février", T::Mon(2)),
    ("mars", T::Mon(3)),
    ("avril", T::Mon(4)),
    ("mai", T::Mon(5)),
    ("juin", T::Mon(6)),
    ("juillet", T::Mon(7)),
    ("août", T::Mon(8)),
    ("septembre", T::Mon(9)),
    ("octobre", T::Mon(10)),
    ("novembre", T::Mon(11)),
    ("décembre", T::Mon(12)),
    ("en semaine", T::Workdays),
    ("tous les jours", T::Often("day")),
    ("chaque jour", T::Often("day")),
    ("chaque semaine", T::Often("week")),
    ("toutes les semaines", T::Often("week")),
    ("tous les mois", T::Often("month")),
    ("chaque mois", T::Often("month")),
    ("tous les ans", T::Often("year")),
    ("chaque année", T::Often("year")),
    ("tous les", T::Every),
    ("chaque", T::Every),
    ("ce week-end", T::Weekend),
    ("week-end", T::Weekend),
    ("weekend", T::Weekend),
    ("prochaine", T::Next),
    ("prochain", T::Next),
    ("ce", T::This),
    ("cette", T::This),
    ("dans", T::In),
    ("à", T::At),
    ("vers", T::At),
    ("le", T::Fill),
    ("de", T::Fill),
    ("minutes", T::Min),
    ("minute", T::Min),
    ("heures", T::Hour),
    ("heure", T::Hour),
    ("jours", T::Days),
    ("jour", T::Days),
    ("semaines", T::Week),
    ("semaine", T::Week),
    ("mois", T::Month),
    ("ans", T::Year),
    ("an", T::Year),
    ("une demi", T::Half),
    ("demie", T::Half),
    ("demi", T::Half),
    ("quart", T::Quarter),
    ("et", T::And),
    ("moins le", T::To),
    ("moins", T::To),
    ("une", T::Num(1)),
    ("un", T::Num(1)),
    ("deux", T::Num(2)),
    ("trois", T::Num(3)),
    ("quatre", T::Num(4)),
    ("cinq", T::Num(5)),
    ("six", T::Num(6)),
    ("sept", T::Num(7)),
    ("huit", T::Num(8)),
    ("neuf", T::Num(9)),
    ("dix", T::Num(10)),
    ("onze", T::Num(11)),
    ("douze", T::Num(12)),
    ("quinze", T::Num(15)),
    ("vingt", T::Num(20)),
    ("trente", T::Num(30)),
];
const PT: Dict = &[
    ("depois de amanhã", T::Day(2)),
    ("amanhã", T::Day(1)),
    ("hoje à noite", T::Part(20)),
    ("hoje", T::Day(0)),
    ("da manhã", T::Am),
    ("de manhã", T::Part(9)),
    ("da tarde", T::Pm),
    ("à tarde", T::Part(15)),
    ("da noite", T::Pm),
    ("à noite", T::Part(20)),
    ("ao meio-dia", T::Noon),
    ("meio-dia", T::Noon),
    ("à meia-noite", T::Midnight),
    ("meia-noite", T::Midnight),
    ("segunda-feira", T::Wd(0)),
    ("terça-feira", T::Wd(1)),
    ("quarta-feira", T::Wd(2)),
    ("quinta-feira", T::Wd(3)),
    ("sexta-feira", T::Wd(4)),
    ("segunda", T::Wd(0)),
    ("terça", T::Wd(1)),
    ("quarta", T::Wd(2)),
    ("quinta", T::Wd(3)),
    ("sexta", T::Wd(4)),
    ("sábado", T::Wd(5)),
    ("domingo", T::Wd(6)),
    ("janeiro", T::Mon(1)),
    ("fevereiro", T::Mon(2)),
    ("março", T::Mon(3)),
    ("abril", T::Mon(4)),
    ("maio", T::Mon(5)),
    ("junho", T::Mon(6)),
    ("julho", T::Mon(7)),
    ("agosto", T::Mon(8)),
    ("setembro", T::Mon(9)),
    ("outubro", T::Mon(10)),
    ("novembro", T::Mon(11)),
    ("dezembro", T::Mon(12)),
    ("dias úteis", T::Workdays),
    ("todos os dias", T::Often("day")),
    ("todo dia", T::Often("day")),
    ("toda semana", T::Often("week")),
    ("todas as semanas", T::Often("week")),
    ("todo mês", T::Often("month")),
    ("todos os meses", T::Often("month")),
    ("todo ano", T::Often("year")),
    ("todos os anos", T::Often("year")),
    ("toda", T::Every),
    ("todo", T::Every),
    ("cada", T::Every),
    ("no fim de semana", T::Weekend),
    ("fim de semana", T::Weekend),
    ("próxima", T::Next),
    ("próximo", T::Next),
    ("esta", T::This),
    ("este", T::This),
    ("daqui a", T::In),
    ("em", T::In),
    ("às", T::At),
    ("à", T::At),
    ("as", T::At),
    ("na", T::Fill),
    ("no", T::Fill),
    ("de", T::Fill),
    ("dia", T::Fill),
    ("minutos", T::Min),
    ("minuto", T::Min),
    ("horas", T::Hour),
    ("hora", T::Hour),
    ("dias", T::Days),
    ("semanas", T::Week),
    ("semana", T::Week),
    ("meses", T::Month),
    ("mês", T::Month),
    ("anos", T::Year),
    ("ano", T::Year),
    ("meia", T::Half),
    ("quinze", T::Num(15)),
    ("e", T::And),
    ("uma", T::Num(1)),
    ("um", T::Num(1)),
    ("duas", T::Num(2)),
    ("dois", T::Num(2)),
    ("três", T::Num(3)),
    ("quatro", T::Num(4)),
    ("cinco", T::Num(5)),
    ("seis", T::Num(6)),
    ("sete", T::Num(7)),
    ("oito", T::Num(8)),
    ("nove", T::Num(9)),
    ("dez", T::Num(10)),
    ("onze", T::Num(11)),
    ("doze", T::Num(12)),
    ("vinte", T::Num(20)),
    ("trinta", T::Num(30)),
];
const IT: Dict = &[
    ("dopodomani", T::Day(2)),
    ("domani", T::Day(1)),
    ("oggi", T::Day(0)),
    ("stasera", T::Part(20)),
    ("stamattina", T::Part(9)),
    ("di mattina", T::Am),
    ("del mattino", T::Am),
    ("mattina", T::Part(9)),
    ("oggi pomeriggio", T::Part(15)),
    ("del pomeriggio", T::Pm),
    ("pomeriggio", T::Part(15)),
    ("di sera", T::Pm),
    ("sera", T::Part(19)),
    ("a mezzogiorno", T::Noon),
    ("mezzogiorno", T::Noon),
    ("a mezzanotte", T::Midnight),
    ("mezzanotte", T::Midnight),
    ("lunedì", T::Wd(0)),
    ("martedì", T::Wd(1)),
    ("mercoledì", T::Wd(2)),
    ("giovedì", T::Wd(3)),
    ("venerdì", T::Wd(4)),
    ("sabato", T::Wd(5)),
    ("domenica", T::Wd(6)),
    ("gennaio", T::Mon(1)),
    ("febbraio", T::Mon(2)),
    ("marzo", T::Mon(3)),
    ("aprile", T::Mon(4)),
    ("maggio", T::Mon(5)),
    ("giugno", T::Mon(6)),
    ("luglio", T::Mon(7)),
    ("agosto", T::Mon(8)),
    ("settembre", T::Mon(9)),
    ("ottobre", T::Mon(10)),
    ("novembre", T::Mon(11)),
    ("dicembre", T::Mon(12)),
    ("giorni feriali", T::Workdays),
    ("ogni giorno", T::Often("day")),
    ("tutti i giorni", T::Often("day")),
    ("ogni settimana", T::Often("week")),
    ("ogni mese", T::Often("month")),
    ("ogni anno", T::Often("year")),
    ("ogni", T::Every),
    ("nel weekend", T::Weekend),
    ("weekend", T::Weekend),
    ("fine settimana", T::Weekend),
    ("prossima", T::Next),
    ("prossimo", T::Next),
    ("questa", T::This),
    ("questo", T::This),
    ("tra", T::In),
    ("fra", T::In),
    ("alle", T::At),
    ("all'", T::At),
    ("verso le", T::At),
    ("il", T::Fill),
    ("di", T::Fill),
    ("minuti", T::Min),
    ("minuto", T::Min),
    ("ore", T::Hour),
    ("ora", T::Hour),
    ("giorni", T::Days),
    ("giorno", T::Days),
    ("settimane", T::Week),
    ("settimana", T::Week),
    ("mesi", T::Month),
    ("mese", T::Month),
    ("anni", T::Year),
    ("anno", T::Year),
    ("mezzora", T::Half),
    ("mezza", T::Half),
    ("mezzo", T::Half),
    ("un quarto", T::Quarter),
    ("quarto", T::Quarter),
    ("e", T::And),
    ("meno", T::To),
    ("una", T::Num(1)),
    ("un", T::Num(1)),
    ("due", T::Num(2)),
    ("tre", T::Num(3)),
    ("quattro", T::Num(4)),
    ("cinque", T::Num(5)),
    ("sei", T::Num(6)),
    ("sette", T::Num(7)),
    ("otto", T::Num(8)),
    ("nove", T::Num(9)),
    ("dieci", T::Num(10)),
    ("undici", T::Num(11)),
    ("dodici", T::Num(12)),
    ("quindici", T::Num(15)),
    ("venti", T::Num(20)),
    ("trenta", T::Num(30)),
];
const HI: Dict = &[
    ("parson", T::Day(2)),
    ("परसों", T::Day(2)),
    ("kal", T::Day(1)),
    ("कल", T::Day(1)),
    ("aaj raat", T::Part(20)),
    ("आज रात", T::Part(20)),
    ("aaj", T::Day(0)),
    ("आज", T::Day(0)),
    ("subah", T::Part(9)),
    ("सुबह", T::Part(9)),
    ("dopahar", T::Part(13)),
    ("दोपहर", T::Part(13)),
    ("shaam ko", T::Part(18)),
    ("shaam", T::Part(18)),
    ("sham ko", T::Part(18)),
    ("sham", T::Part(18)),
    ("शाम को", T::Part(18)),
    ("शाम", T::Part(18)),
    ("raat ko", T::Part(20)),
    ("raat", T::Part(20)),
    ("रात को", T::Part(20)),
    ("रात", T::Part(20)),
    ("somvaar", T::Wd(0)),
    ("somvar", T::Wd(0)),
    ("सोमवार", T::Wd(0)),
    ("mangalvaar", T::Wd(1)),
    ("mangalvar", T::Wd(1)),
    ("मंगलवार", T::Wd(1)),
    ("budhvaar", T::Wd(2)),
    ("budhvar", T::Wd(2)),
    ("बुधवार", T::Wd(2)),
    ("guruvaar", T::Wd(3)),
    ("guruvar", T::Wd(3)),
    ("गुरुवार", T::Wd(3)),
    ("shukravaar", T::Wd(4)),
    ("shukravar", T::Wd(4)),
    ("शुक्रवार", T::Wd(4)),
    ("shanivaar", T::Wd(5)),
    ("shanivar", T::Wd(5)),
    ("शनिवार", T::Wd(5)),
    ("ravivaar", T::Wd(6)),
    ("ravivar", T::Wd(6)),
    ("रविवार", T::Wd(6)),
    ("itvaar", T::Wd(6)),
    ("जनवरी", T::Mon(1)),
    ("फरवरी", T::Mon(2)),
    ("फ़रवरी", T::Mon(2)),
    ("मार्च", T::Mon(3)),
    ("अप्रैल", T::Mon(4)),
    ("मई", T::Mon(5)),
    ("जून", T::Mon(6)),
    ("जुलाई", T::Mon(7)),
    ("अगस्त", T::Mon(8)),
    ("सितंबर", T::Mon(9)),
    ("अक्टूबर", T::Mon(10)),
    ("नवंबर", T::Mon(11)),
    ("दिसंबर", T::Mon(12)),
    ("har roz", T::Often("day")),
    ("roz", T::Often("day")),
    ("har din", T::Often("day")),
    ("हर रोज़", T::Often("day")),
    ("हर रोज", T::Often("day")),
    ("रोज़", T::Often("day")),
    ("रोज", T::Often("day")),
    ("हर दिन", T::Often("day")),
    ("har hafte", T::Often("week")),
    ("हर हफ्ते", T::Often("week")),
    ("har mahine", T::Often("month")),
    ("हर महीने", T::Often("month")),
    ("har saal", T::Often("year")),
    ("हर साल", T::Often("year")),
    ("har", T::Every),
    ("हर", T::Every),
    ("agle", T::Next),
    ("अगले", T::Next),
    ("is", T::This),
    ("इस", T::This),
    ("minute mein", T::Min),
    ("minute", T::Min),
    ("मिनट में", T::Min),
    ("मिनट", T::Min),
    ("ghante mein", T::Hour),
    ("ghante", T::Hour),
    ("घंटे में", T::Hour),
    ("घंटे", T::Hour),
    ("din mein", T::Days),
    ("din", T::Days),
    ("दिन में", T::Days),
    ("दिन", T::Days),
    ("hafte mein", T::Week),
    ("hafte", T::Week),
    ("हफ्ते में", T::Week),
    ("हफ्ते", T::Week),
    ("mahine", T::Month),
    ("महीने", T::Month),
    ("baje", T::Oclock),
    ("बजे", T::Oclock),
    ("ko", T::Fill),
    ("को", T::Fill),
    ("saadhe", T::HalfPlus),
    ("sadhe", T::HalfPlus),
    ("साढ़े", T::HalfPlus),
    ("साढे", T::HalfPlus),
    ("sava", T::QuarterPlus),
    ("सवा", T::QuarterPlus),
    ("paune", T::QuarterLess),
    ("पौने", T::QuarterLess),
    ("ek", T::Num(1)),
    ("do", T::Num(2)),
    ("teen", T::Num(3)),
    ("chaar", T::Num(4)),
    ("char", T::Num(4)),
    ("paanch", T::Num(5)),
    ("panch", T::Num(5)),
    ("chhah", T::Num(6)),
    ("chhe", T::Num(6)),
    ("saat", T::Num(7)),
    ("aath", T::Num(8)),
    ("nau", T::Num(9)),
    ("das", T::Num(10)),
    ("gyarah", T::Num(11)),
    ("barah", T::Num(12)),
    ("bees", T::Num(20)),
    ("एक", T::Num(1)),
    ("दो", T::Num(2)),
    ("तीन", T::Num(3)),
    ("चार", T::Num(4)),
    ("पांच", T::Num(5)),
    ("पाँच", T::Num(5)),
    ("छह", T::Num(6)),
    ("छः", T::Num(6)),
    ("सात", T::Num(7)),
    ("आठ", T::Num(8)),
    ("नौ", T::Num(9)),
    ("दस", T::Num(10)),
    ("ग्यारह", T::Num(11)),
    ("बारह", T::Num(12)),
    ("बीस", T::Num(20)),
];

fn dict(l: Lang) -> Dict {
    match l {
        Lang::En => EN,
        Lang::De => DE,
        Lang::Es => ES,
        Lang::Fr => FR,
        Lang::Pt => PT,
        Lang::It => IT,
        Lang::Hi => HI,
    }
}

#[derive(Clone, Copy, Debug)]
struct Tok {
    t: T,
    a: usize,
    b: usize,
}

/// Devanagari digits are digits too.
fn plain_digits(s: &str) -> String {
    s.chars()
        .map(|c| match c {
            '०'..='९' => char::from(b'0' + (c as u32 - '०' as u32) as u8),
            _ => c,
        })
        .collect()
}

fn small(s: &str) -> Option<i64> {
    (!s.is_empty() && s.len() <= 4 && s.bytes().all(|b| b.is_ascii_digit()))
        .then(|| s.parse().ok())
        .flatten()
}

/// One word that carries a time or a date by itself: `9:30`, `9h30`, `9.30`, `7pm`, `12.03.`, `3/12`, `2026-03-14`.
fn numeric(word: &str, h: &Habits) -> Option<T> {
    let w = plain_digits(word).to_lowercase();
    let w = w.trim_end_matches([',', ';', '!', '?']);
    for (end, pm) in [
        ("am", false),
        ("pm", true),
        ("a.m.", false),
        ("p.m.", true),
        ("a.m", false),
        ("p.m", true),
    ] {
        if let Some(n) = w.strip_suffix(end) {
            let (a, b) = n.split_once([':', '.']).unwrap_or((n, "0"));
            let (a, b) = (small(a)?, small(b)?);
            if (1..=12).contains(&a) && b < 60 {
                return Some(T::Clock(a % 12 + if pm { 12 } else { 0 }, b));
            }
        }
    }
    let clock = |a: &str, b: &str| -> Option<T> {
        let (x, y) = (small(a)?, small(b)?);
        (x < 24 && y < 60 && b.len() == 2).then_some(T::Clock(x, y))
    };
    if let Some((a, b)) = w.split_once(':') {
        return clock(a, b);
    }
    if h.lang == Lang::Fr || h.lang == Lang::Pt {
        if let Some((a, b)) = w.split_once('h') {
            let a = small(a)?;
            let b = if b.is_empty() { 0 } else { small(b)? };
            return (a < 24 && b < 60).then_some(T::Clock(a, b));
        }
    }
    let p: Vec<&str> = w.split('-').collect();
    if p.len() == 3 && p[0].len() == 4 {
        return date(small(p[2])?, small(p[1])?, Some(small(p[0])?));
    }
    for sep in ['/', '.'] {
        if !w.contains(sep) {
            continue;
        }
        let p: Vec<&str> = w.trim_end_matches(sep).split(sep).collect();
        if (2..=3).contains(&p.len()) {
            let (a, b) = (small(p[0])?, small(p[1])?);
            let y = match p.get(2) {
                Some(y) => Some(small(y).map(|y| if y < 100 { 2000 + y } else { y })?),
                None => None,
            };
            let (d, m) = if sep == '/' && (h.month_first || b > 12) && a <= 12 {
                (b, a)
            } else {
                (a, b)
            };
            // `9.30` is a time and `12.03.` a date. `12.03` is a date where dates are written so.
            if sep == '.' && p.len() == 2 && !w.ends_with('.') {
                if let Some(c) = clock(p[0], p[1]).filter(|_| p[1].len() == 2 && (b == 0 || b > 12)) {
                    return Some(c);
                }
                if h.lang == Lang::En || p[1].len() != 2 {
                    return None; // 2.5 is a number
                }
            }
            return date(d, m, y);
        }
    }
    for end in ["st", "nd", "rd", "th", "er", "º", "."] {
        if let Some(n) = w.strip_suffix(end).and_then(small) {
            return Some(T::Num(n));
        }
    }
    small(w).map(T::Num)
}

/// `twenty five`, `twenty-five` or `twenty-first` at the start of `s`, and how long that is.
fn tens(s: &str) -> Option<(usize, T)> {
    let (ten, n) = [("twenty", 20), ("thirty", 30), ("forty", 40), ("fifty", 50)]
        .into_iter()
        .find(|(w, _)| s.starts_with(w))?;
    let rest = s[ten.len()..].strip_prefix([' ', '-'])?;
    let word = rest.split(|c: char| !c.is_alphabetic()).next().unwrap_or("");
    let one = EN.iter().find(|(w, _)| *w == word)?.1;
    let t = match one {
        T::Num(x @ 1..=9) => T::Num(n + x),
        T::Nth(x @ 1..=9) => T::Nth(n + x),
        _ => return None,
    };
    Some((ten.len() + 1 + word.len(), t))
}

fn date(d: i64, m: i64, y: Option<i64>) -> Option<T> {
    let good = (1..=12).contains(&m)
        && d >= 1
        && d <= month_days(y.unwrap_or(2024), m)
        && y.is_none_or(|y| (1970..2200).contains(&y));
    good.then_some(T::Date(d, m, y))
}

fn tokens(text: &str, h: &Habits) -> Vec<Tok> {
    let low = text.to_lowercase();
    // Lowercasing changes the length of a few letters. Then the places would not fit: read it as it is.
    let low = if low.len() == text.len() {
        low
    } else {
        text.to_string()
    };
    let mut dicts = vec![dict(h.lang)];
    if h.lang != Lang::En {
        dicts.push(EN);
    }
    let mut out = vec![];
    let mut i = 0;
    while i < low.len() {
        let rest = &low[i..];
        let c = rest.chars().next().unwrap_or(' ');
        if c.is_whitespace() || ",;!?()".contains(c) {
            i += c.len_utf8();
            continue;
        }
        let word_end = i + rest
            .find(|c: char| c.is_whitespace() || ",;!?()".contains(c))
            .unwrap_or(rest.len());
        let mut best: Option<(usize, T)> = None;
        for (n, d) in dicts.iter().enumerate() {
            for (w, t) in d.iter() {
                if rest.starts_with(w) && best.is_none_or(|(l, _)| w.len() > l) {
                    let next = rest[w.len()..].chars().next();
                    // English words inside another language: only those that carry a time by themselves.
                    let own = n == 0 || matches!(t, T::Day(_) | T::Wd(_) | T::Mon(_) | T::Pm | T::Am);
                    if own
                        && (w.ends_with('\'')
                            || next.is_none_or(|c| {
                                !(c.is_alphanumeric() || c == '\'' || c == '-')
                                    && !('\u{900}'..='\u{97f}').contains(&c)
                            }))
                    {
                        best = Some((w.len(), *t));
                    }
                }
            }
        }
        if h.lang == Lang::En {
            best = tens(rest).or(best);
        }
        let (t, len) = match best {
            Some((l, t)) => (t, l),
            None => (numeric(&text[i..word_end], h).unwrap_or(T::Word), word_end - i),
        };
        out.push(Tok { t, a: i, b: i + len });
        i += len;
        // A full stop that belongs to the word.
        if t != T::Word && low[i..].starts_with('.') {
            i += 1;
        }
    }
    out
}

/// How far from now something is, in English: `in 2 hours and 30 minutes`, `after 20 minutes`, `2 hours from now`, `in a couple of
/// days`, and `Alarm for 2 hours`, which is no alarm at two. Where it stands, its seconds and its whole days.
fn span(text: &str) -> Option<(usize, usize, i64, i64)> {
    let mut words: Vec<(usize, usize, String)> = vec![];
    for w in text.split_whitespace() {
        let a = w.as_ptr() as usize - text.as_ptr() as usize;
        let bare = w.trim_matches(|c: char| ",.;!?".contains(c));
        let a = a + w.find(bare).unwrap_or(0);
        // `20min` is two words.
        let cut = bare
            .find(|c: char| c.is_alphabetic())
            .filter(|n| *n > 0 && bare[..*n].chars().all(|c| c.is_ascii_digit() || c == '.'));
        let mut put = |a: usize, w: &str| words.push((a, a + w.len(), w.to_lowercase()));
        match cut {
            Some(n) => {
                put(a, &bare[..n]);
                put(a + n, &bare[n..]);
            }
            None if !bare.is_empty() => match bare.split_once('-') {
                Some((x, y)) if !x.is_empty() && !y.is_empty() => {
                    put(a, x);
                    put(a + x.len() + 1, y);
                }
                _ => put(a, bare),
            },
            None => {}
        }
    }
    let at = |i: usize| words.get(i).map_or("", |w| w.2.as_str());
    let unit = |s: &str| -> Option<i64> {
        Some(match s {
            "s" | "sec" | "secs" | "second" | "seconds" => 1,
            "m" | "min" | "mins" | "minute" | "minutes" => 60,
            "h" | "hr" | "hrs" | "hour" | "hours" => 3600,
            "d" | "day" | "days" => 86_400,
            "week" | "weeks" => 604_800,
            _ => return None,
        })
    };
    let number = |i: usize| -> Option<(f64, usize)> {
        let w = at(i);
        if w == "a" || w == "an" {
            return Some((1.0, i + 1));
        }
        if let Ok(n) = w.parse::<f64>() {
            return w.starts_with(|c: char| c.is_ascii_digit()).then_some((n, i + 1));
        }
        let of = |w: &str| {
            EN.iter().find(|(x, _)| *x == w).and_then(|(_, t)| match t {
                T::Num(n) => Some(*n as f64),
                _ => None,
            })
        };
        let n = of(w)?;
        match of(at(i + 1)) {
            Some(one) if (20.0..100.0).contains(&n) && one < 10.0 => Some((n + one, i + 2)),
            _ => Some((n, i + 1)),
        }
    };
    // One amount with its unit: the seconds of the unit, how many, and what follows.
    let part = |i: usize| -> Option<(i64, f64, usize)> {
        let skip = |i: usize, w: &str| if at(i) == w { i + 1 } else { i };
        let an = |i: usize| if at(i) == "a" || at(i) == "an" { i + 1 } else { i };
        if at(i) == "half" {
            let u = an(i + 1);
            return Some((unit(at(u))?, 0.5, u + 1));
        }
        let q = an(i);
        for (w, n) in [("quarter", 0.25), ("couple", 2.0), ("few", 3.0)] {
            if at(q) == w {
                let u = an(skip(q + 1, "of"));
                return Some((unit(at(u))?, n, u + 1));
            }
        }
        let (mut n, mut j) = number(i)?;
        if at(j) == "and" && at(j + 1) == "a" && at(j + 2) == "half" && unit(at(j + 3)).is_some() {
            (n, j) = (n + 0.5, j + 3);
        }
        let u = unit(at(j))?;
        j += 1;
        if at(j) == "and" && at(j + 1) == "a" && at(j + 2) == "half" && unit(at(j + 3)).is_none() {
            (n, j) = (n + 0.5, j + 3);
        }
        Some((u, n, j))
    };
    let mut i = 0;
    while i < words.len() {
        let mut j = i;
        let (mut last, mut all) = (i64::MAX, 0.0);
        while let Some((u, n, next)) = part(if j > i && at(j) == "and" { j + 1 } else { j }) {
            if u >= last {
                break;
            }
            (last, all, j) = (u, all + n * u as f64, next);
        }
        if j == i {
            i += 1;
            continue;
        }
        let lead = i > 0 && matches!(at(i - 1), "in" | "after" | "within");
        let tail = match (at(j), at(j + 1)) {
            ("later", _) => 1,
            ("from", "now" | "today") => 2,
            _ => 0,
        };
        // "Alarm for 2 hours". Nothing else is meant so without "in".
        let b = i - (i > 0 && matches!(at(i - 1), "for" | "at")) as usize;
        let alarm = b > 0 && (at(b - 1) == "alarm" || b > 1 && at(b - 2) == "wake" && at(b - 1) == "up");
        if (lead || tail > 0 || alarm) && (60.0..34_000_000.0).contains(&all) {
            let from = if lead || tail > 0 && i > 0 && at(i - 1) == "for" {
                i - 1
            } else if alarm {
                b
            } else {
                i
            };
            let days = if last >= 86_400 { all as i64 / 86_400 } else { 0 };
            return Some((words[from].0, words[j + tail - 1].1, all as i64, days));
        }
        i = j;
    }
    None
}

/// Reads a time out of a sentence. `None` when it names none.
pub fn when(text: &str, now: u64, zone: &Zone, h: &Habits) -> Option<When> {
    let k = tokens(text, h);
    let at = |i: usize| k.get(i).map(|t| t.t).unwrap_or(T::Word);
    let mut used = vec![false; k.len()];
    let local = zone.local(now);
    let today = local.div_euclid(DAY as i64);
    let minute = local.rem_euclid(DAY as i64) / 60_000;

    let mut day: Option<i64> = None;
    let mut clock: Option<(i64, i64)> = None;
    let mut exact = false; // am, pm, 24-hour or a word like noon
    let mut part: Option<i64> = None;
    let mut every: Option<&'static str> = None;
    let mut sure = true;
    let mut moment: Option<u64> = None;
    let mut weekday_named: Option<i64> = None;
    let mut monthly: Option<i64> = None;

    if let Some((a, b, seconds, days)) = (h.lang == Lang::En).then(|| span(text)).flatten() {
        for (u, t) in used.iter_mut().zip(&k) {
            *u = t.a >= a && t.b <= b;
        }
        if days > 0 {
            day = Some(today + days);
        } else {
            moment = Some(now + seconds as u64 * 1000);
        }
    }

    let num = |i: usize| match at(i) {
        T::Num(n) => Some((n, 1)),
        T::A => Some((1, 1)),
        T::In => None,
        _ => None,
    };
    let mut i = 0;
    while i < k.len() {
        if used[i] {
            i += 1;
            continue;
        }
        let mut take = 0;
        match at(i) {
            // "in 20 minutes", "in half an hour", "in an hour and a half", "20 minute mein"
            T::In | T::Num(_) | T::HalfPlus if moment.is_none() && day.is_none() => {
                let lead = (at(i) == T::In) as usize;
                let mut j = i + lead;
                let (mut n, mut half) = (None, 0);
                if at(j) == T::Half {
                    (n, half) = (Some(0), 1);
                    j += 1;
                    if at(j) == T::A {
                        j += 1;
                    }
                } else if at(j) == T::HalfPlus {
                    half = 1;
                    j += 1;
                }
                if n.is_none() {
                    if let Some((x, l)) = num(j) {
                        n = Some(x);
                        j += l;
                    }
                }
                let unit = at(j);
                let last_word = k.get(j).map(|t| &text[t.a..t.b]).unwrap_or("");
                let hindi_in = last_word.ends_with("mein") || last_word.ends_with("में");
                if let (Some(n), true) = (n, lead == 1 || hindi_in) {
                    let mut minutes = match unit {
                        T::Min => Some(n * 60 + half * 30),
                        T::Hour => Some(n * 3600 + half * 1800),
                        _ => None,
                    };
                    let days = match unit {
                        T::Days => Some(n),
                        T::Week => Some(n * 7),
                        T::Month | T::Year => {
                            let (y, m, d) = civil(today);
                            let months = y * 12 + m as i64 - 1 + if unit == T::Year { n * 12 } else { n };
                            let (y, m) = (months.div_euclid(12), months.rem_euclid(12) + 1);
                            Some(days_from_civil(y, m, (d as i64).min(month_days(y, m))) - today)
                        }
                        _ => None,
                    };
                    j += 1;
                    if unit == T::Hour && at(j) == T::And {
                        // "an hour and a half", "una hora y media"
                        let q = if at(j + 1) == T::A { j + 2 } else { j + 1 };
                        if at(q) == T::Half {
                            minutes = minutes.map(|m| m + 1800);
                            j = q + 1;
                        }
                    }
                    if let Some(s) = minutes.filter(|s| *s > 0 && *s < 400 * 86400) {
                        moment = Some(now + s as u64 * 1000);
                        take = j - i;
                    } else if let Some(d) = days.filter(|d| (1..36600).contains(d)) {
                        day = Some(today + d);
                        take = j - i;
                    }
                }
            }
            _ => {}
        }
        if take == 0 {
            let lead = (i..i + 3)
                .take_while(|x| matches!(at(*x), T::At | T::Fill | T::This))
                .count();
            let is_at = (i..i + lead).any(|x| at(x) == T::At);
            let j = i + lead;
            match at(j) {
                T::Day(d) if day.is_none() => {
                    day = Some(today + d);
                    take = lead + 1;
                }
                T::Part(p) if part.is_none() => {
                    part = Some(p);
                    take = lead + 1;
                }
                T::Noon if clock.is_none() => {
                    (clock, exact, take) = (Some((12, 0)), true, lead + 1);
                }
                T::Midnight if clock.is_none() => {
                    (clock, exact, take) = (Some((24, 0)), true, lead + 1);
                }
                T::Workdays if every.is_none() => {
                    (every, take) = (Some("weekdays"), lead + 1);
                }
                T::Often(e) if every.is_none() => {
                    (every, take) = (Some(e), lead + 1);
                }
                T::Weekend if day.is_none() => {
                    let to = (5 - weekday(today)).rem_euclid(7);
                    (day, take) = (Some(today + to), lead + 1);
                }
                T::Every => match at(j + 1) {
                    T::Wd(w) if every.is_none() => {
                        (every, weekday_named, take) = (Some("week"), Some(w), lead + 2);
                    }
                    T::Part(p) if every.is_none() => {
                        (every, part, take) = (Some("day"), Some(p), lead + 2);
                    }
                    _ => {}
                },
                T::Next => match at(j + 1) {
                    T::Wd(w) if day.is_none() => {
                        // "Next Friday" is the one in the week after this. Some mean the coming one.
                        day = Some(today - weekday(today) + 7 + w);
                        (sure, take) = (false, lead + 2);
                    }
                    T::Week if day.is_none() => {
                        day = Some(today + 7);
                        take = lead + 2;
                    }
                    T::Month if day.is_none() => {
                        let (y, m, d) = civil(today);
                        let (y, m) = if m == 12 { (y + 1, 1) } else { (y, m as i64 + 1) };
                        day = Some(days_from_civil(y, m, (d as i64).min(month_days(y, m))));
                        take = lead + 2;
                    }
                    T::Year if day.is_none() => {
                        let (y, m, d) = civil(today);
                        day = Some(days_from_civil(
                            y + 1,
                            m as i64,
                            (d as i64).min(month_days(y + 1, m as i64)),
                        ));
                        take = lead + 2;
                    }
                    _ => {}
                },
                T::Wd(w) if day.is_none() && weekday_named.is_none() => {
                    weekday_named = Some(w);
                    take = lead + 1;
                    // "viernes próximo", "vendredi prochain", "a week on Friday"
                    if at(j + 1) == T::Next {
                        take += 1;
                    }
                    let s = text[k[j].a..k[j].b].to_lowercase();
                    let plural = (h.lang == Lang::En && s.ends_with("days"))
                        || (h.lang == Lang::De && s.ends_with("tags"));
                    if plural && every.is_none() {
                        every = Some("week");
                    }
                }
                T::Date(d, m, y) if day.is_none() => {
                    day = Some(coming(d, m, y, today));
                    take = lead + 1;
                }
                // "14 March", "March 14", "14 de marzo de 2026"
                T::Num(d) | T::Nth(d) if day.is_none() && !is_at && (1..=31).contains(&d) => {
                    let m = if at(j + 1) == T::Fill { j + 2 } else { j + 1 };
                    // "the first of every month"
                    if at(m) == T::Often("month") && m > j + 1 && every.is_none() {
                        let (y, this, _) = civil(today);
                        let first = y * 12 + this as i64 - 1;
                        monthly = Some(d);
                        day = (first..first + 9)
                            .map(|x| (x.div_euclid(12), x.rem_euclid(12) + 1))
                            .filter(|(y, m)| d <= month_days(*y, *m))
                            .map(|(y, m)| days_from_civil(y, m, d))
                            .find(|x| *x >= today);
                        (every, take) = (Some("month"), m + 1 - i);
                    }
                    if let T::Mon(mm) = at(m) {
                        let mut e = m + 1;
                        let y = match (at(e), at(e + 1)) {
                            (T::Num(y), _) if y > 1970 => Some((y, 1)),
                            (T::Fill, T::Num(y)) if y > 1970 => Some((y, 2)),
                            _ => None,
                        };
                        e += y.map(|y| y.1).unwrap_or(0);
                        if d <= month_days(y.map(|y| y.0).unwrap_or(2024), mm) {
                            day = Some(coming(d, mm, y.map(|y| y.0), today));
                            take = e - i;
                        }
                    }
                }
                T::Mon(m) if day.is_none() => {
                    // "May the third". "I may first" is no date.
                    if let (T::Fill, T::Nth(d)) = (at(j + 1), at(j + 2)) {
                        if d <= month_days(2024, m) {
                            day = Some(coming(d, m, None, today));
                            take = lead + 3;
                        }
                    }
                    if let T::Num(d) = at(j + 1) {
                        let y = match at(j + 2) {
                            T::Num(y) if y > 1970 => Some(y),
                            _ => None,
                        };
                        if d >= 1 && d <= month_days(y.unwrap_or(2024), m) {
                            day = Some(coming(d, m, y, today));
                            take = lead + 2 + y.is_some() as usize;
                        }
                    }
                }
                _ => {}
            }
            if take == 0 && clock.is_none() {
                if let Some((c, ex, l)) = clock_at(&k, j, is_at, h) {
                    (clock, exact, take) = (Some(c), ex, lead + l);
                }
            }
            // A number alone after a day: "Friday 9", "tomorrow 5".
            if take == 0 && clock.is_none() && (day.is_some() || weekday_named.is_some()) {
                if let T::Num(n @ 1..=23) = at(j) {
                    let after = at(j + 1);
                    if used[..i].last() == Some(&true) && after == T::Word && j + 1 >= k.len() {
                        (clock, sure, take) = (Some((n, 0)), false, lead + 1);
                    }
                }
            }
        }
        if take > 0 {
            take += (h.lang == Lang::Hi && at(i + take) == T::Fill) as usize;
            for u in used.iter_mut().skip(i).take(take) {
                *u = true;
            }
            i += take;
        } else {
            i += 1;
        }
    }
    if used.iter().all(|u| !u) {
        return None;
    }
    let low = format!(" {} ", text.to_lowercase());
    let alarm = ALARM.iter().any(|w| low.trim_start().starts_with(w));
    let early = WAKING.iter().any(|w| low.contains(w))
        // Nobody sets one for two at night without saying so.
        || alarm && (day.is_some() || weekday_named.is_some()) && clock.is_some_and(|c| c.0 >= 4);
    let timed = clock.is_some() || part.is_some() || moment.is_some();
    let at_ms = if let Some(m) = moment {
        m
    } else {
        let mut hm = clock.or(part.map(|p| (p, 0))).unwrap_or((9, 0));
        if clock.is_some() && !exact {
            // Seven to seven is the day people mean, unless they say more.
            hm.0 = match part {
                Some(p) if p >= 12 && hm.0 < 12 => hm.0 + 12,
                Some(_) => hm.0,
                None if hm.0 < 7 && hm.0 > 0 && !early => hm.0 + 12,
                None => hm.0,
            };
        }
        let mins = hm.0 * 60 + hm.1;
        let day = match (day, weekday_named) {
            // The day of this month is today, and the time is over.
            (Some(d), _) if monthly.is_some() && d == today && mins <= minute => {
                let (y, m, _) = civil(today);
                let next = y * 12 + m as i64;
                (next..next + 8)
                    .map(|x| (x.div_euclid(12), x.rem_euclid(12) + 1))
                    .find(|(y, m)| monthly.is_some_and(|d| d <= month_days(*y, *m)))
                    .map_or(d, |(y, m)| days_from_civil(y, m, monthly.unwrap_or(1)))
            }
            (Some(d), _) => d,
            (None, Some(w)) => {
                // "Friday", written on a Friday, is the next one: today would be called today.
                let to = (w - weekday(today)).rem_euclid(7);
                let again = every.is_some() && to == 0 && mins > minute;
                today + if to == 0 && !again { 7 } else { to }
            }
            (None, None) if every == Some("weekdays") => {
                let mut d = today + (mins <= minute) as i64;
                while weekday(d) > 4 {
                    d += 1;
                }
                d
            }
            (None, None) => {
                if mins > minute {
                    today
                } else if clock.is_some()
                    && !exact
                    && !early
                    && part.is_none()
                    && hm.0 < 12
                    && mins + 720 > minute
                    && every.is_none()
                {
                    // "At 8", said at nine in the morning, is eight in the evening.
                    hm.0 += 12;
                    today
                } else {
                    today + 1
                }
            }
        };
        zone.utc((day * 1440 + hm.0 * 60 + hm.1) * 60_000)
    };
    let mut left = String::new();
    let mut took = String::new();
    let mut end = 0;
    let mut i = 0;
    while i < k.len() {
        if used[i] {
            let s = i;
            while i < k.len() && used[i] {
                i += 1;
            }
            left.push_str(&text[end..k[s].a]);
            if !took.is_empty() {
                took.push(' ');
            }
            took.push_str(&text[k[s].a..k[i - 1].b]);
            end = k[i - 1].b;
        } else {
            i += 1;
        }
    }
    left.push_str(&text[end..]);
    let mut left = left
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .replace(" ,", ",");
    for lead in [
        "remind me to ",
        "remind me ",
        "erinnere mich an ",
        "recuérdame ",
        "rappelle-moi de ",
        "lembrar de ",
        "ricordami di ",
    ] {
        if left.to_lowercase().starts_with(lead) && left.is_char_boundary(lead.len()) {
            left = left[lead.len()..].to_string();
        }
    }
    let left = left
        .trim_matches(|c: char| c.is_whitespace() || ",;.-–".contains(c))
        .to_string();
    Some(When {
        at: at_ms,
        every: every.map(str::to_string),
        text: left,
        took,
        sure,
        timed,
    })
}

/// The next time a date comes round. With a year it is that year.
fn coming(d: i64, m: i64, y: Option<i64>, today: i64) -> i64 {
    if let Some(y) = y {
        return days_from_civil(y, m, d);
    }
    let (now, _, _) = civil(today);
    (now..now + 9)
        .filter(|y| d <= month_days(*y, m))
        .map(|y| days_from_civil(y, m, d))
        .find(|x| *x >= today)
        .unwrap_or(today)
}

/// A time of the day starting at word `i`: the hour and minute, whether that is exact, and how many words.
fn clock_at(k: &[Tok], i: usize, led: bool, h: &Habits) -> Option<((i64, i64), bool, usize)> {
    let at = |i: usize| k.get(i).map(|t| t.t).unwrap_or(T::Word);
    let half_day = |n: i64, l: usize| -> (i64, bool, usize) {
        match at(i + l) {
            T::Am if n <= 12 => (n % 12, true, l + 1),
            T::Pm if n <= 12 => (n % 12 + 12, true, l + 1),
            _ => (n, n > 12 || n == 0, l),
        }
    };
    let hour = |t: T| match t {
        T::Num(n @ 0..=24) => Some(n),
        _ => None,
    };
    match at(i) {
        T::Clock(a, b) => {
            // `9:30` may be the evening when nothing says so; `21:30` and `09:30` may not.
            let (a, exact, l) = half_day(a, 1);
            let l = l + (at(i + l) == T::Oclock) as usize;
            let written = k[i].b - k[i].a;
            Some(((a, b), exact || written >= 5 || a < 7, l))
        }
        T::Half => {
            // "half nine" and "half past nine" are 9:30, "halb neun" is 8:30.
            let past = (at(i + 1) == T::Past) as usize;
            let n = hour(at(i + 1 + past))?;
            let (n, e, l) = half_day(n, 2 + past);
            if h.lang == Lang::De && past == 0 {
                return Some((((n + 23) % 24, 30), e, l));
            }
            Some(((n, 30), e, l))
        }
        T::HalfPlus | T::QuarterPlus | T::QuarterLess => {
            let n = hour(at(i + 1))?;
            let l = 2 + (at(i + 2) == T::Oclock) as usize;
            Some(match at(i) {
                T::HalfPlus => ((n, 30), false, l),
                T::QuarterPlus => ((n, 15), false, l),
                _ => ((n - 1, 45), false, l),
            })
        }
        T::Quarter | T::Num(_)
            if matches!(at(i + 1), T::Past | T::To) && matches!(h.lang, Lang::En | Lang::De) =>
        {
            let m = if let T::Num(m) = at(i) { m } else { 15 };
            let n = hour(at(i + 2)).filter(|_| m < 60)?;
            let (n, e, l) = half_day(n, 3);
            Some(if at(i + 1) == T::Past {
                ((n, m), e, l)
            } else {
                (((n + 23) % 24, 60 - m), e, l)
            })
        }
        T::Num(n @ 0..=24) => {
            // "nueve y media", "nove e mezza", "neuf heures et quart", "neun uhr dreißig"
            let mut l = 1;
            let mut said = led;
            if matches!(at(i + l), T::Oclock)
                || (h.lang == Lang::Fr || h.lang == Lang::Pt) && at(i + l) == T::Hour
            {
                l += 1;
                said = true;
            }
            let mut m = 0;
            match (at(i + l), at(i + l + 1)) {
                (T::And, T::Half) => (m, l, said) = (30, l + 2, true),
                (T::And, T::Quarter) => (m, l, said) = (15, l + 2, true),
                (T::And, T::Num(x @ 1..=59)) if h.lang != Lang::En => (m, l, said) = (x, l + 2, true),
                (T::To, T::Quarter) if h.lang != Lang::En => {
                    return Some((((n + 23) % 24, 45), false, l + 2))
                }
                (T::To, T::Num(x @ 1..=59)) if h.lang != Lang::En => {
                    return Some((((n + 23) % 24, 60 - x), false, l + 2))
                }
                (T::Num(x @ 1..=59), _) if l == 2 => (m, l) = (x, l + 1),
                // "six thirty". In digits it would be "6:30", and "at 6 30 people come" is no time.
                (T::Num(x @ 10..=59), _)
                    if h.lang == Lang::En && led && k[i].b - k[i].a > 2 && k[i + 1].b - k[i + 1].a > 2 =>
                {
                    (m, l) = (x, l + 1)
                }
                _ => {}
            }
            let (n2, e, l2) = half_day(n, l);
            said |= l2 > l;
            // A bare number is no time: "buy 5 apples". Nor is it one before a unit: "at 5 euros".
            (said && !matches!(at(i + l2), T::Min | T::Days | T::Week | T::Month | T::Mon(_))).then_some((
                (n2, m),
                e,
                l2,
            ))
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Thursday, 12 March 2026, 10:00 in Berlin, with the clocks changing on 29 March and 25 October.
    fn berlin() -> Zone {
        let ms = |y, m, d, h: i64| ((days_from_civil(y, m, d) * 24 + h) * 3_600_000) as u64;
        Zone(vec![
            (0, 60),
            (ms(2026, 3, 29, 1), 120),
            (ms(2026, 10, 25, 1), 60),
            (ms(2027, 3, 28, 1), 120),
        ])
    }
    fn now() -> u64 {
        berlin().utc((days_from_civil(2026, 3, 12) * 24 + 10) * 3_600_000)
    }
    fn show(z: &Zone, ms: u64) -> String {
        let l = z.local(ms);
        let m = l.rem_euclid(DAY as i64) / 60_000;
        format!(
            "{} {:02}:{:02}",
            day_name(l.div_euclid(DAY as i64)),
            m / 60,
            m % 60
        )
    }
    fn ask(locale: &str, s: &str) -> Option<(String, String, String)> {
        let z = berlin();
        when(s, now(), &z, &Habits::of(locale)).map(|w| (show(&z, w.at), w.every.unwrap_or_default(), w.text))
    }

    #[test]
    fn a_week_starts_as_the_country_does() {
        for (locale, sunday) in [
            ("en_US.UTF-8", true),
            ("en-IN", true),
            ("de_DE", false),
            ("en", false),
            ("pt_BR", true),
            ("", false),
        ] {
            assert_eq!(Habits::of(locale).sunday, sunday, "{locale}");
        }
        assert!(Habits::of("en_US.UTF-8").month_first);
    }

    #[test]
    fn two_hundred_ways_to_say_when() {
        // locale | sentence | what it means | repeats | what is left
        let table = include_str!("../tests/when.txt");
        let mut bad = vec![];
        let mut n = 0;
        for line in table
            .lines()
            .filter(|l| !l.trim().is_empty() && !l.starts_with('#'))
        {
            let c: Vec<&str> = line.split('|').map(str::trim).collect();
            n += 1;
            let got = ask(c[0], c[1]);
            let want = (c[2] != "-").then(|| (c[2].to_string(), c[3].to_string(), c[4].to_string()));
            if got != want {
                bad.push(format!("{line}\n     got {got:?}"));
            }
        }
        assert!(bad.is_empty(), "{} of {n} wrong:\n{}", bad.len(), bad.join("\n"));
        assert!(n >= 200, "only {n}");
    }

    #[test]
    fn clocks_that_change_and_travelling() {
        let z = berlin();
        // Half past two does not exist on 29 March: it rings at half past three.
        let w = when("alarm 29.03. um 2:30 uhr", now(), &z, &Habits::of("de_DE")).unwrap();
        assert_eq!(show(&z, w.at), "2026-03-29 03:30");
        // It exists twice on 25 October: the first counts.
        let w = when("25.10. um 02:30", now(), &z, &Habits::of("de_DE")).unwrap();
        assert_eq!(z.offset(w.at), 120 * 60_000);
        // "Tomorrow at 9" keeps its hour across the change.
        let sat = z.utc((days_from_civil(2026, 3, 28) * 24 + 12) * 3_600_000);
        let w = when("tomorrow at 9", sat, &z, &Habits::of("en_GB")).unwrap();
        assert_eq!(show(&z, w.at), "2026-03-29 09:00");
        // In another zone the same words mean that zone's clock.
        let ny = Zone::fixed(-240);
        let w = when("tomorrow at 9", now(), &ny, &Habits::of("en_US")).unwrap();
        assert_eq!(show(&ny, w.at), "2026-03-13 09:00");
        // Just before midnight, tomorrow is a minute away.
        let late = z.utc((days_from_civil(2026, 3, 12) * 1440 + 1439) * 60_000);
        let w = when("tomorrow at midnight", late, &z, &Habits::of("en_GB")).unwrap();
        assert_eq!(show(&z, w.at), "2026-03-14 00:00");
        let w = when("at midnight", late, &z, &Habits::of("en_GB")).unwrap();
        assert_eq!(show(&z, w.at), "2026-03-13 00:00");
    }

    #[test]
    fn days_and_back() {
        for d in [-800_000, -1, 0, 59, 60, 11_016, 20_525, 400_000] {
            let (y, m, x) = civil(d);
            assert_eq!(days_from_civil(y, m as i64, x as i64), d);
        }
        assert_eq!(day_name(20524), "2026-03-12");
        assert_eq!(weekday(20524), 3);
    }
}
