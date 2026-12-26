using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace FloatingNote
{
    internal sealed class Mark
    {
        public string Layer;
        public int Start, End, Tone;
        public Mark Clip(int start, int end, int shift) => new Mark {
            Layer = Layer, Tone = Tone, Start = Math.Max(Start,start)+shift, End = Math.Min(End,end)+shift
        };
    }

    internal sealed class Row
    {
        public string Kind = "body", Text = "", Context = "";
        public int Shade = -1;
        public List<Mark> Marks = new List<Mark>();
        internal bool Task => Kind == "todo" || Kind == "done";
        internal string NextKind => Task ? "todo" : Kind == "bullet" ? "bullet" : "body";

        static readonly Dictionary<string,string> prefixes = new Dictionary<string,string> {
            {"h1","# "}, {"h2","## "}, {"h3","### "}, {"todo","- [ ] "}, {"done","- [x] "}, {"bullet","- "}, {"body",""}
        };

        internal static Row Parse(string text)
        {
            var row = new Row { Text = text };
            row.ParsePrefix();
            row.ParseBold();
            return row;
        }

        internal bool ParsePrefix()
        {
            foreach (var kind in new[] {"todo","done","h1","h2","h3","bullet"}) {
                string token = prefixes[kind];
                if (!Text.StartsWith(token, StringComparison.OrdinalIgnoreCase) &&
                    !(kind == "bullet" && Text.StartsWith("* ", StringComparison.Ordinal))) continue;
                ChangeText(Text.Substring(token.Length));
                Kind = kind;
                return true;
            }
            return false;
        }

        internal void ParseBold()
        {
            foreach (Match m in Regex.Matches(Text, @"\*\*([^*]+)\*\*").Cast<Match>().Reverse()) {
                ChangeText(Text.Remove(m.Index + m.Length - 2, 2));
                ChangeText(Text.Remove(m.Index, 2));
                Paint("bold", m.Index, m.Index + m.Length - 4, 0);
            }
        }

        internal string Markdown()
        {
            var sb = new StringBuilder(Text);
            foreach (var m in Marks.Where(x=>x.Layer == "bold").OrderByDescending(x=>x.Start))
                sb.Insert(m.End,"**").Insert(m.Start,"**");
            return prefixes[Kind] + sb.ToString();
        }

        internal void Paint(string layer, int start, int end, int tone)
        {
            if (layer=="row") { Shade = tone; return; }
            if (end <= start) return;
            var result = new List<Mark>();
            foreach (var m in Marks) {
                if (m.Layer != layer || m.Start >= end || m.End <= start) result.Add(m);
                else {
                    if (m.Start < start) result.Add(m.Clip(0,start,0));
                    if (m.End > end) result.Add(m.Clip(end,Text.Length,0));
                }
            }
            if (tone >= 0) result.Add(new Mark { Layer=layer, Tone=tone, Start=start, End=end });
            Marks = result;
            Normalize();
        }

        void Normalize()
        {
            var result = new List<Mark>();
            foreach(var m in Marks.Where(x=>x.End>x.Start).OrderBy(x=>x.Layer).ThenBy(x=>x.Start)) {
                var prev = result.LastOrDefault();
                if (prev!=null && prev.Layer==m.Layer && prev.Tone==m.Tone && prev.End==m.Start) prev.End=m.End;
                else result.Add(m);
            }
            Marks = result;
        }

        // 只移动被改动的区间，保留两侧字符的位置和标记。
        internal void ChangeText(string text)
        {
            int left=0, suffix=0, n=Math.Min(text.Length,Text.Length);
            while (left<n && Text[left]==text[left]) left++;
            while (suffix<n-left && Text[Text.Length-1-suffix]==text[text.Length-1-suffix]) suffix++;
            int right=Text.Length-suffix, shift=text.Length-Text.Length;
            foreach(var mark in Marks) {
                if (mark.End<=left) continue;
                if (mark.Start>=right) mark.Start+=shift;
                else if (mark.Start>left) mark.Start=left;
                mark.End=mark.End>=right ? mark.End+shift : left;
            }
            Text=text;
            Normalize();
        }

        internal Row Slice(int start, int end) => new Row {
            Text=Text.Substring(start,end-start), Kind=Kind, Shade=Shade,
            Marks=Marks.Where(m=>m.Start<end && m.End>start).Select(m=>m.Clip(start,end,-start)).ToList()
        };

        internal void Join(Row other)
        {
            Marks.AddRange(other.Marks.Select(m=>m.Clip(0,other.Text.Length,Text.Length)));
            Text+=other.Text;
            Normalize();
        }
    }

    internal sealed class Book
    {
        public string Day = Today;
        public List<Row> Rows = new List<Row>{new Row()};
        public Dictionary<string,List<Row>> Past = new Dictionary<string,List<Row>>();
        public bool? Dark;
        public int Modifiers = 3, KeyCode = 78;
        public double Width = 384, Height = 466;
        public double? Left, Top;
        internal static string Today => DateTime.Now.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture);
        internal static JavaScriptSerializer Json => new JavaScriptSerializer { MaxJsonLength = int.MaxValue };
        internal static string[] Lines(string note) => note.Replace("\r\n","\n").Replace('\r','\n').Split('\n');

        internal List<Row> Completed()
        {
            var path = new string[3];
            var completed = new List<Row>();
            foreach(var row in Rows) {
                if (row.Kind.StartsWith("h")) {
                    int depth = row.Kind[1]-'1';
                    path[depth]=row.Text;
                    Array.Clear(path,depth+1,2-depth);
                }
                if(row.Kind=="done") {
                    var copy=row.Slice(0,row.Text.Length);
                    copy.Context=string.Join(" › ",path.Where(x=>!string.IsNullOrWhiteSpace(x)));
                    completed.Add(copy);
                }
            }
            return completed;
        }

        internal bool Roll(string today)
        {
            if (Day==today) return false;
            var done=Completed();
            if (done.Count>0) {
                if(!Past.ContainsKey(Day)) Past[Day]=new List<Row>();
                Past[Day].AddRange(done);
                Rows.RemoveAll(x=>x.Kind=="done");
                if(Rows.Count==0) Rows.Add(new Row());
            }
            Day=today;
            return true;
        }

        internal static Book Load(string file)
        {
            if (!File.Exists(file)) return new Book();
            var value=Json.Deserialize<Book>(File.ReadAllText(file));
            if(value?.Rows==null || value.Rows.Count==0 || value.Past==null || value.Day==null)
                throw new InvalidDataException("便签文件不完整。");
            return value;
        }

        internal void Save(string file)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            File.WriteAllText(file+".tmp",Json.Serialize(this),new UTF8Encoding(false));
            if(File.Exists(file)) File.Replace(file+".tmp",file,null);
            else File.Move(file+".tmp",file);
        }
    }
}
