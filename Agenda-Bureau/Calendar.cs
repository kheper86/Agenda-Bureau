using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;

public class CalendarItem {
    public string Title { get; set; }
    public string CalendarName { get; set; }
    public string CalendarColor { get; set; }
    public DateTime Start { get; set; }
    public DateTime End { get; set; }
    public bool AllDay { get; set; }
}

public static class CalendarReader {
    class Stamp { public DateTime Wall; public TimeZoneInfo Zone; public bool Day;
        public DateTime Utc { get { return TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(Wall, DateTimeKind.Unspecified), Zone); } }
    }
    class Ev { public Dictionary<string,List<string>> P = new Dictionary<string,List<string>>(StringComparer.OrdinalIgnoreCase);
        public string First(string k) { return P.ContainsKey(k) ? P[k][0] : ""; }
    }
    static readonly CultureInfo Inv = CultureInfo.InvariantCulture;
    static readonly Dictionary<string,string> Zones = new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase) {
        {"Europe/Paris","Romance Standard Time"},{"Europe/Brussels","Romance Standard Time"},{"Europe/Madrid","Romance Standard Time"},
        {"Europe/Berlin","W. Europe Standard Time"},{"Europe/Amsterdam","W. Europe Standard Time"},{"Europe/Rome","W. Europe Standard Time"},
        {"Europe/London","GMT Standard Time"},{"Europe/Zurich","W. Europe Standard Time"},{"Europe/Lisbon","GMT Standard Time"},
        {"America/New_York","Eastern Standard Time"},{"America/Toronto","Eastern Standard Time"},{"America/Montreal","Eastern Standard Time"},
        {"America/Chicago","Central Standard Time"},{"America/Denver","Mountain Standard Time"},{"America/Los_Angeles","Pacific Standard Time"},
        {"America/Vancouver","Pacific Standard Time"},{"Asia/Tokyo","Tokyo Standard Time"},{"Asia/Kolkata","India Standard Time"},
        {"Australia/Sydney","AUS Eastern Standard Time"},{"Pacific/Auckland","New Zealand Standard Time"},{"UTC","UTC"},{"Etc/UTC","UTC"},{"Etc/GMT","UTC"}
    };
    static TimeZoneInfo Zone(string id) {
        if (String.IsNullOrEmpty(id)) return TimeZoneInfo.Local;
        try { return TimeZoneInfo.FindSystemTimeZoneById(id); } catch {}
        if (Zones.ContainsKey(id)) return TimeZoneInfo.FindSystemTimeZoneById(Zones[id]);
        throw new FormatException("Fuseau horaire non reconnu : " + id);
    }
    static Stamp ParseStamp(string line) {
        int colon = line.IndexOf(':'); if (colon < 0) throw new FormatException();
        string head = line.Substring(0,colon), val = line.Substring(colon+1).Trim();
        Match tz = Regex.Match(head, @"(?:^|;)TZID=""?([^;""\r\n]+)", RegexOptions.IgnoreCase);
        bool day = Regex.IsMatch(val,@"^\d{8}$");
        bool utc = val.EndsWith("Z",StringComparison.OrdinalIgnoreCase);
        DateTime wall = DateTime.ParseExact(utc ? val.Substring(0,val.Length-1) : val,
            day ? "yyyyMMdd" : "yyyyMMdd'T'HHmmss", Inv, DateTimeStyles.None);
        return new Stamp { Wall = DateTime.SpecifyKind(wall,DateTimeKind.Unspecified), Zone = day ? TimeZoneInfo.Local : utc ? TimeZoneInfo.Utc : Zone(tz.Success ? tz.Groups[1].Value : ""), Day=day };
    }
    static string Unescape(string s) {
        return Regex.Replace(s, @"\\([nN,;\\])", m => m.Groups[1].Value.ToLowerInvariant()=="n" ? "\n" : m.Groups[1].Value);
    }
    static List<Ev> ReadEvents(string raw) {
        raw = Regex.Replace(raw.Replace("\r\n","\n").Replace('\r','\n'), "\n[ \t]", "");
        var result = new List<Ev>(); Ev cur = null; int depth=0;
        foreach (string line in raw.Split('\n')) {
            if (line.Equals("BEGIN:VEVENT",StringComparison.OrdinalIgnoreCase)) { cur=new Ev(); depth=0; continue; }
            if (cur==null) continue;
            if (line.Equals("END:VEVENT",StringComparison.OrdinalIgnoreCase)) { result.Add(cur); cur=null; continue; }
            if (line.StartsWith("BEGIN:",StringComparison.OrdinalIgnoreCase)) { depth++; continue; }
            if (line.StartsWith("END:",StringComparison.OrdinalIgnoreCase)) { depth--; continue; }
            if (depth != 0) continue;
            int p=line.IndexOf(':'); if (p<0) continue;
            string key=line.Substring(0,p).Split(';')[0].ToUpperInvariant();
            if (!cur.P.ContainsKey(key)) cur.P[key]=new List<string>();
            cur.P[key].Add(line);
        }
        return result;
    }
    static string Value(string line) { int p=line.IndexOf(':'); return p<0 ? "" : line.Substring(p+1); }
    static IEnumerable<Stamp> Dates(Ev e,string key) {
        if (!e.P.ContainsKey(key)) yield break;
        foreach (string l in e.P[key]) {
            int p=l.IndexOf(':'); string prefix=l.Substring(0,p+1);
            foreach (string v in l.Substring(p+1).Split(',')) yield return ParseStamp(prefix+v);
        }
    }
    static int DayCode(string s) {
        string[] names={"SU","MO","TU","WE","TH","FR","SA"};
        for(int i=0;i<7;i++) if(s.EndsWith(names[i],StringComparison.Ordinal)) return i;
        return -1;
    }
    static bool NumMatch(string list, int value, int negativeValue) {
        if(String.IsNullOrEmpty(list)) return true;
        return list.Split(',').Any(s => { int n; return Int32.TryParse(s,out n) && (n==value || n==negativeValue); });
    }
    static bool MatchDay(string token, DateTime d) {
        if (DayCode(token)!=(int)d.DayOfWeek) return false;
        string prefix=token.Substring(0,token.Length-2); int n;
        if(prefix.Length==0) return true;
        if(!Int32.TryParse(prefix,out n)) return false;
        return n>0 ? (d.Day-1)/7+1==n : -((DateTime.DaysInMonth(d.Year,d.Month)-d.Day)/7+1)==n;
    }
    static IEnumerable<DateTime> Recur(Stamp start, string rule, DateTime limitUtc) {
        var r=new Dictionary<string,string>(StringComparer.OrdinalIgnoreCase);
        foreach(string part in rule.Split(';')) { int i=part.IndexOf('='); if(i>0) r[part.Substring(0,i)]=part.Substring(i+1); }
        if(!r.ContainsKey("FREQ")) yield break;
        string freq=r["FREQ"]; if(freq!="DAILY" && freq!="WEEKLY" && freq!="MONTHLY" && freq!="YEARLY") yield break;
        int interval=1, count=Int32.MaxValue, tmp;
        if(r.ContainsKey("INTERVAL") && Int32.TryParse(r["INTERVAL"],out tmp) && tmp>0) interval=tmp;
        if(r.ContainsKey("COUNT") && Int32.TryParse(r["COUNT"],out tmp)) count=tmp;
        DateTime until=DateTime.MaxValue;
        if(r.ContainsKey("UNTIL")) { string u=r["UNTIL"]; try { until=ParseStamp("X:"+u).Utc; } catch {} }
        string byday=r.ContainsKey("BYDAY") ? r["BYDAY"] : "";
        string md=r.ContainsKey("BYMONTHDAY") ? r["BYMONTHDAY"] : "";
        string bm=r.ContainsKey("BYMONTH") ? r["BYMONTH"] : "";
        string pos=r.ContainsKey("BYSETPOS") ? r["BYSETPOS"] : "";
        int wk=1; if(r.ContainsKey("WKST")) { int w=DayCode(r["WKST"]); if(w>=0) wk=w; }
        DateTime origin=start.Wall.Date;
        DateTime week0=origin.AddDays(-((7+(int)origin.DayOfWeek-wk)%7));
        DateTime period=freq=="WEEKLY" ? week0 : freq=="MONTHLY" ? new DateTime(origin.Year,origin.Month,1) : freq=="YEARLY" ? new DateTime(origin.Year,1,1) : origin;
        int emitted=0;
        for(int step=0; step<200000; step++) {
            DateTime next;
            try { next=freq=="DAILY" ? period.AddDays(interval) : freq=="WEEKLY" ? period.AddDays(7.0*interval) : freq=="MONTHLY" ? period.AddMonths(interval) : period.AddYears(interval); } catch { yield break; }
            var candidates=new List<DateTime>();
            int days=freq=="DAILY" ? 1 : freq=="WEEKLY" ? 7 : freq=="MONTHLY" ? DateTime.DaysInMonth(period.Year,period.Month) : (DateTime.IsLeapYear(period.Year)?366:365);
            for(int j=0;j<days;j++) {
                DateTime d=period.AddDays(j);
                if(!NumMatch(bm,d.Month,d.Month-13)) continue;
                if(!NumMatch(md,d.Day,d.Day-DateTime.DaysInMonth(d.Year,d.Month)-1)) continue;
                if(byday.Length>0 && !byday.Split(',').Any(x=>MatchDay(x,d))) continue;
                if(freq=="WEEKLY" && byday.Length==0 && d.DayOfWeek!=origin.DayOfWeek) continue;
                if(freq=="MONTHLY" && byday.Length==0 && md.Length==0 && d.Day!=origin.Day) continue;
                if(freq=="YEARLY" && byday.Length==0 && md.Length==0 && d.Day!=origin.Day) continue;
                if(freq=="YEARLY" && bm.Length==0 && byday.Length==0 && md.Length==0 && d.Month!=origin.Month) continue;
                candidates.Add(d.Add(start.Wall.TimeOfDay));
            }
            if(pos.Length>0) {
                var chosen=new SortedSet<DateTime>();
                foreach(string s in pos.Split(',')) { int n; if(Int32.TryParse(s,out n) && n!=0) { int idx=n>0?n-1:candidates.Count+n; if(idx>=0 && idx<candidates.Count) chosen.Add(candidates[idx]); } }
                candidates=chosen.ToList();
            }
            foreach(DateTime d in candidates) {
                if(d<start.Wall) continue;
                DateTime utc;
                try { utc=TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(d,DateTimeKind.Unspecified),start.Zone); } catch { continue; }
                if(utc>until || utc>limitUtc) yield break;
                if(emitted>=count) yield break;
                emitted++; yield return d;
            }
            period=next;
            if(period.Date > limitUtc.Date.AddDays(2)) yield break;
        }
    }
    static string Key(Stamp s) { return s.Day ? "D"+s.Wall.ToString("yyyyMMdd",Inv) : "T"+s.Utc.Ticks.ToString(Inv); }
    static CalendarItem Make(Ev e, Stamp s, TimeSpan duration) {
        DateTime start=s.Day ? s.Wall.Date : TimeZoneInfo.ConvertTimeFromUtc(s.Utc,TimeZoneInfo.Local);
        DateTime end=s.Day ? start+duration : TimeZoneInfo.ConvertTimeFromUtc(s.Utc+duration,TimeZoneInfo.Local);
        string title=Unescape(Value(e.First("SUMMARY"))); if(String.IsNullOrWhiteSpace(title)) title="Sans titre";
        return new CalendarItem {Title=title,Start=start,End=end,AllDay=s.Day};
    }
    static TimeSpan Duration(Ev e,Stamp s) {
        if(e.First("DTEND").Length>0) { Stamp end=ParseStamp(e.First("DTEND")); return s.Day ? end.Wall.Date-s.Wall.Date : end.Utc-s.Utc; }
        return s.Day ? TimeSpan.FromDays(1) : TimeSpan.Zero;
    }
    public static List<CalendarItem> Read(string raw, DateTime now, int days) {
        if(raw.IndexOf("BEGIN:VCALENDAR",StringComparison.OrdinalIgnoreCase)<0) throw new FormatException("Le lien ne renvoie pas un calendrier iCal.");
        var events=ReadEvents(raw); var result=new List<CalendarItem>();
        var exceptions=new Dictionary<string,Ev>();
        foreach(Ev e in events) if(e.First("RECURRENCE-ID").Length>0) {
            try { exceptions[Value(e.First("UID"))+"|"+Key(ParseStamp(e.First("RECURRENCE-ID")))]=e; } catch {}
        }
        DateTime limit=now.AddDays(days); DateTime limitUtc=TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(limit,DateTimeKind.Unspecified),TimeZoneInfo.Local);
        foreach(Ev e in events) {
            try {
                if(Value(e.First("STATUS")).Equals("CANCELLED",StringComparison.OrdinalIgnoreCase) || e.First("DTSTART").Length==0) continue;
                Stamp s=ParseStamp(e.First("DTSTART")); TimeSpan dur=Duration(e,s);
                if(e.First("RECURRENCE-ID").Length>0) { Add(result,Make(e,s,dur),now,limit); continue; }
                string uid=Value(e.First("UID")); var excluded=new HashSet<string>(Dates(e,"EXDATE").Select(Key)); var seen=new HashSet<string>();
                Action<Stamp> add = x => { string k=Key(x); if(seen.Add(k) && !excluded.Contains(k) && !exceptions.ContainsKey(uid+"|"+k)) Add(result,Make(e,x,dur),now,limit); };
                add(s);
                foreach(string l in e.P.ContainsKey("RRULE") ? e.P["RRULE"] : new List<string>()) {
                    foreach(DateTime wall in Recur(s,Value(l),limitUtc)) add(new Stamp {Wall=wall,Zone=s.Zone,Day=s.Day});
                }
                foreach(Stamp x in Dates(e,"RDATE")) add(x);
            } catch (FormatException) { throw; }
        }
        return result.OrderBy(x=>x.Start).ThenBy(x=>x.Title).ToList();
    }
    static void Add(List<CalendarItem> list,CalendarItem x,DateTime now,DateTime limit) {
        if(x.Start<limit && (x.End>now || (x.End==x.Start && x.Start>=now))) list.Add(x);
    }
}
