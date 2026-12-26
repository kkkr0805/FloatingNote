using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Documents;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;

namespace FloatingNote
{
    internal sealed partial class NoteWindow
    {
        readonly RichTextBox editor = new RichTextBox {
            BorderThickness=new Thickness(0), Background=Brushes.Transparent, Padding=new Thickness(0),
            IsDocumentEnabled=true, IsUndoEnabled=false, IsInactiveSelectionHighlightEnabled=true,
            AllowDrop=false, VerticalScrollBarVisibility=ScrollBarVisibility.Auto,
            HorizontalScrollBarVisibility=ScrollBarVisibility.Disabled, FontSize=15
        };
        bool drawing;
        readonly List<Snapshot> undo = new List<Snapshot>(), redo = new List<Snapshot>();
        struct Pos
        {
            internal int Line, Offset;
            internal Pos(int line,int offset) { Line=line; Offset=offset; }
        }
        sealed class Snapshot
        {
            internal string Data;
            internal Pos At;
        }
        static readonly int[,] colors = {
            {0xB52232,0xFF989F,0xFFCFCE,0x693339,0xFFE9E8,0x47282F},
            {0xA74204,0xFFAF79,0xFFDCB7,0x623F25,0xFFF0DE,0x462F21},
            {0x856000,0xFFDB65,0xFFE88A,0x5F501E,0xFFF5C6,0x40381F},
            {0x117445,0x81DCA7,0xBCF0CE,0x21533B,0xDFF7E7,0x203D30},
            {0x006D76,0x6EDAE0,0xB0ECEB,0x175259,0xDCF6F4,0x183D40},
            {0x1859B9,0x94C4FF,0xC6E1FF,0x294D76,0xE4F0FF,0x22364F},
            {0x7038BE,0xC9ACFF,0xE3D3FF,0x503875,0xF0E9FF,0x392D50},
            {0xA92270,0xFFA6D7,0xFFD2E6,0x6C3051,0xFFEBF4,0x49273B}
        };
        Brush Ink(int tone,int column)
        {
            int c=colors[tone,column+(dark?1:0)];
            return new SolidColorBrush(Color.FromRgb((byte)(c>>16),(byte)(c>>8),(byte)c));
        }

        void InitEditor()
        {
            var doc=editor.Document;
            doc.PagePadding=new Thickness(7,7,7,10);
            doc.ColumnWidth=double.PositiveInfinity;
            doc.FontFamily=FontFamily;
            doc.FontSize=15;
            editor.ContextMenu=null;
            editor.PreviewKeyDown+=EditKey;
            editor.TextChanged+=(s,e)=>NativeChange();
            DataObject.AddPastingHandler(editor,(s,e)=>{
                e.CancelCommand();
                var text=e.DataObject.GetData(DataFormats.UnicodeText) as string;
                if(!string.IsNullOrEmpty(text)) ReplaceRange(text,false);
            });
            Body.Content=editor;
        }

        Paragraph ParagraphFor(Row row,bool archive=false)
        {
            bool done=row.Kind=="done", list=row.Task || row.Kind=="bullet";
            var p=new Paragraph {
                Margin=new Thickness(0,0,0,3), Padding=new Thickness(list?27:4,3,4,3), TextIndent=list?-23:0,
                FontSize=row.Kind=="h1"?23:row.Kind=="h2"?20:row.Kind=="h3"?17:15,
                FontWeight=row.Kind.StartsWith("h")?FontWeights.SemiBold:FontWeights.Normal,
                Foreground=(Brush)Resources[done && !archive ? MutedKey:TextKey], Tag=row
            };
            if(row.Shade>=0) p.Background=Ink(row.Shade,4);
            if(row.Task && !archive) {
                var check=new CheckBox { IsChecked=done, Focusable=false, Width=23, Cursor=Cursors.Hand,
                    VerticalContentAlignment=VerticalAlignment.Center, ToolTip=done?"取消完成":"标记完成" };
                check.Content=new Border {
                    Width=15,Height=15,HorizontalAlignment=HorizontalAlignment.Left,CornerRadius=new CornerRadius(4),
                    Background=done?(Brush)Resources[AccentKey]:Brushes.Transparent,
                    BorderBrush=(Brush)Resources[done?AccentKey:MutedKey],BorderThickness=new Thickness(done?0:1.3),
                    Child=done?CheckMark(15,1.65):null
                };
                var slot=new FrameworkElementFactory(typeof(ContentPresenter));
                slot.SetValue(ContentPresenter.ContentProperty,new TemplateBindingExtension(ContentControl.ContentProperty));
                check.Template=new ControlTemplate(typeof(CheckBox)){VisualTree=slot};
                System.Windows.Automation.AutomationProperties.SetName(check,check.ToolTip.ToString());
                check.Click+=(s,e)=>Toggle((Row)p.Tag);
                p.Inlines.Add(new InlineUIContainer(check){BaselineAlignment=BaselineAlignment.Center});
            } else if(list) {
                p.Inlines.Add(new InlineUIContainer(new TextBlock { Text=done?"✓":"•", Width=23,
                    Foreground=(Brush)Resources[AccentKey] }){BaselineAlignment=BaselineAlignment.Center});
            }
            int start=0;
            var ends=row.Marks.SelectMany(m=>new[]{m.Start,m.End}).Concat(new[]{row.Text.Length}).Distinct().OrderBy(x=>x);
            foreach(int end in ends) {
                if(end<=start) continue;
                var run=new Run(row.Text.Substring(start,end-start));
                if(done && !archive) run.TextDecorations=TextDecorations.Strikethrough;
                foreach(var m in row.Marks.Where(m=>m.Start<=start && m.End>=end)) {
                    if(m.Layer=="ink") run.Foreground=Ink(m.Tone,0);
                    if(m.Layer=="marker") run.Background=Ink(m.Tone,2);
                    if(m.Layer=="bold") run.FontWeight=FontWeights.Bold;
                }
                p.Inlines.Add(run);
                start=end;
            }
            if(row.Text.Length==0) p.Inlines.Add(new Run(""));
            return p;
        }

        Pos Position(TextPointer point)
        {
            int line=0;
            foreach(var p in editor.Document.Blocks.OfType<Paragraph>()) {
                if(point.CompareTo(p.ContentEnd)<=0) {
                    int offset=0;
                    foreach(var run in p.Inlines.OfType<Run>()) {
                        if(point.CompareTo(run.ContentStart)<=0) break;
                        if(point.CompareTo(run.ContentEnd)<0) {
                            offset+=new TextRange(run.ContentStart,point).Text.Length;
                            break;
                        }
                        offset+=run.Text.Length;
                    }
                    return new Pos(line,offset);
                }
                line++;
            }
            return new Pos(book.Rows.Count-1,book.Rows.Last().Text.Length);
        }

        TextPointer Pointer(Pos pos)
        {
            var p=(Paragraph)editor.Document.Blocks.ElementAt(Math.Min(book.Rows.Count-1,pos.Line));
            int n=Math.Max(0,pos.Offset);
            foreach(var run in p.Inlines.OfType<Run>()) {
                if(n<=run.Text.Length) return run.ContentStart.GetPositionAtOffset(n,LogicalDirection.Forward);
                n-=run.Text.Length;
            }
            return p.ContentEnd;
        }

        void Render(Pos at,Pos? end=null)
        {
            drawing=true;
            try {
                editor.CaretBrush=editor.Foreground=(Brush)Resources[TextKey];
                editor.Document.Blocks.Clear();
                foreach(var row in book.Rows) editor.Document.Blocks.Add(ParagraphFor(row));
                editor.Selection.Select(Pointer(at),Pointer(end??at));
            } finally { drawing=false; }
        }

        Snapshot Capture(Pos pos) => new Snapshot { At=pos,Data=Book.Json.Serialize(book.Rows) };
        void Remember(Pos pos)
        {
            redo.Clear();
            undo.Add(Capture(pos));
            if(undo.Count>100) undo.RemoveAt(0);
        }
        void Restore(List<Snapshot> from,List<Snapshot> to)
        {
            if(from.Count==0) return;
            to.Add(Capture(Position(editor.CaretPosition)));
            var last=from.Last();
            from.RemoveAt(from.Count-1);
            book.Rows=Book.Json.Deserialize<List<Row>>(last.Data);
            Changed(last.At);
        }

        void Changed(Pos at,Pos? end=null)
        {
            Render(at,end);
            Save();
            if(!folded && !history) editor.Focus();
        }

        // 输入法组合过程保留原文档，只有识别出 Markdown 标记时才重排。
        void NativeChange()
        {
            if(drawing) return;
            var ps=editor.Document.Blocks.OfType<Paragraph>().ToList();
            if(ps.Count==0) return;
            var pos=Position(editor.CaretPosition);
            var rows=new List<Row>();
            bool changed=ps.Count!=book.Rows.Count;
            for(int i=0;i<ps.Count;i++) {
                var p=ps[i];
                var text=string.Concat(p.Inlines.OfType<Run>().Select(x=>x.Text));
                var row=p.Tag as Row ?? new Row();
                if(row.Text!=text) {
                    var copy=row.Slice(0,row.Text.Length);
                    copy.ChangeText(text);
                    row=copy;
                    changed=true;
                }
                rows.Add(row);
            }
            if(!changed) {
                if(ps.Where((p,i)=>(rows[i].Task || rows[i].Kind=="bullet") && !p.Inlines.OfType<InlineUIContainer>().Any()).Any())
                    Dispatcher.BeginInvoke(DispatcherPriority.Input,new Action(()=>Render(Position(editor.CaretPosition))));
                return;
            }
            Remember(pos);
            book.Rows=rows;
            for(int i=0;i<ps.Count;i++) ps[i].Tag=rows[i];
            Save();
            if(pos.Line<rows.Count) {
                var current=rows[pos.Line];
                if(current.Text.EndsWith(" ") || current.Text.EndsWith("**") || current.Task && !ps[pos.Line].Inlines.OfType<InlineUIContainer>().Any())
                    Dispatcher.BeginInvoke(DispatcherPriority.Input,new Action(()=>FormatTyped(current)));
            }
        }

        void FormatTyped(Row row)
        {
            if(!book.Rows.Contains(row)) return;
            var pos=Position(editor.CaretPosition);
            int before=row.Text.Length;
            if(row.Kind=="body") row.ParsePrefix();
            else if(row.Kind=="bullet" && (row.Text.StartsWith("[ ] ") || row.Text.StartsWith("[x] ",StringComparison.OrdinalIgnoreCase))) {
                row.Kind=row.Text[1]==' '?"todo":"done";
                row.ChangeText(row.Text.Substring(4));
            }
            row.ParseBold();
            var p=(Paragraph)editor.Document.Blocks.ElementAt(book.Rows.IndexOf(row));
            if(before==row.Text.Length && !(row.Task && !p.Inlines.OfType<InlineUIContainer>().Any())) return;
            if(book.Rows.IndexOf(row)==pos.Line) pos.Offset=Math.Max(0,pos.Offset+row.Text.Length-before);
            Changed(pos);
        }

        void Toggle(Row row)
        {
            if(!row.Task) return;
            CheckDay();
            if(!book.Rows.Contains(row)) return;
            var pos=Position(editor.CaretPosition);
            Remember(pos);
            row.Kind=row.Kind=="done"?"todo":"done";
            Changed(pos);
        }

        void Format(string action,int tone=0)
        {
            var a=Position(editor.Selection.Start);
            var b=Position(editor.Selection.End);
            bool same=a.Line==b.Line && a.Offset==b.Offset;
            Remember(a);
            for(int i=a.Line;i<=b.Line;i++) {
                var row=book.Rows[i];
                int start=i==a.Line && !same?a.Offset:0, end=i==b.Line && !same?b.Offset:row.Text.Length;
                if(action=="bold" || action=="row" || action=="ink" || action=="marker") {
                    int color=action=="bold" && row.Marks.Any(x=>x.Layer=="bold" && x.Start<=start && x.End>=end)?-1:tone;
                    row.Paint(action,start,end,color);
                } else row.Kind=row.Kind==action || action=="todo" && row.Task ? "body":action;
            }
            Changed(a,b);
        }

        void ReplaceRange(string text,bool enter)
        {
            var a=Position(editor.Selection.Start);
            var b=Position(editor.Selection.End);
            var first=book.Rows[a.Line];
            var last=book.Rows[b.Line];
            Remember(a);
            if(enter && a.Line==b.Line && first.Text=="" && first.Kind!="body") {
                first.Kind="body";
                Changed(a);
                return;
            }
            bool replacingAll=a.Line==0 && a.Offset==0 && b.Line==book.Rows.Count-1 &&
                b.Offset==last.Text.Length && !editor.Selection.IsEmpty;
            var prefix=replacingAll?new Row():first.Slice(0,a.Offset);
            var tail=last.Slice(b.Offset,last.Text.Length);
            var lines=Book.Lines(text);
            var next=new List<Row>();
            for(int i=0;i<lines.Length;i++) {
                bool inline=i==0 && (prefix.Text.Length>0 || prefix.Kind!="body");
                var row=inline ? new Row {Text=lines[i],Kind=prefix.Kind} : Row.Parse(lines[i]);
                if(inline) row.ParseBold();
                if(i==0) {
                    prefix.Kind=row.Kind;
                    prefix.Join(row);
                    row=prefix;
                } else if(enter) {
                    row.Kind=first.NextKind;
                    if(tail.Text.Length>0) row.Shade=last.Shade;
                }
                next.Add(row);
            }
            var caret=new Pos(a.Line+lines.Length-1,next.Last().Text.Length);
            next.Last().Join(tail);
            book.Rows.RemoveRange(a.Line,b.Line-a.Line+1);
            book.Rows.InsertRange(a.Line,next);
            Changed(caret);
        }

        void EditKey(object sender, KeyEventArgs e)
        {
            var mod=Keyboard.Modifiers;
            var pos=Position(editor.CaretPosition);
            var row=book.Rows[pos.Line];
            e.Handled=true;
            if((e.Key==Key.Back || e.Key==Key.Delete) && DeleteBoundary(e.Key,pos)) return;
            if(mod==ModifierKeys.Control) {
                switch(e.Key) {
                    case Key.Z: Restore(undo,redo); break;
                    case Key.Y: Restore(redo,undo); break;
                    case Key.B: Format("bold"); break;
                    case Key.D0: Format("body"); break;
                    case Key.D1: Format("h1"); break;
                    case Key.D2: Format("h2"); break;
                    case Key.D3: Format("h3"); break;
                    case Key.Enter: Toggle(row); break;
                    case Key.X:
                        if(!editor.Selection.IsEmpty) {
                            try { Clipboard.SetText(editor.Selection.Text); ReplaceRange("",false); }
                            catch(System.Runtime.InteropServices.ExternalException) { Tip("剪贴板正忙，请重试"); }
                        }
                        break;
                    case Key.I: case Key.U: case Key.E: case Key.L: case Key.R: case Key.J: break;
                    default: e.Handled=false; break;
                }
            } else if(mod==(ModifierKeys.Shift|ModifierKeys.Control)) {
                if(e.Key==Key.T) Format("todo");
                else if(e.Key==Key.L) Format("bullet");
                else if(e.Key==Key.Z) Restore(redo,undo);
                else e.Handled=false;
            } else if(e.Key==Key.Enter) ReplaceRange("\n",true);
            else e.Handled=false;
        }

        bool DeleteBoundary(Key key, Pos pos)
        {
            if(!editor.Selection.IsEmpty) {ReplaceRange("",false);return true;}
            if(key==Key.Back && pos.Offset==0) {
                if(book.Rows[pos.Line].Kind!="body") Format("body");
                else if(pos.Line>0) {
                    editor.Selection.Select(Pointer(new Pos(pos.Line-1,book.Rows[pos.Line-1].Text.Length)),Pointer(pos));
                    ReplaceRange("",false);
                }
                return true;
            }
            if(key==Key.Delete && pos.Offset==book.Rows[pos.Line].Text.Length) {
                if(pos.Line+1<book.Rows.Count) {
                    editor.Selection.Select(Pointer(pos),Pointer(new Pos(pos.Line+1,0)));
                    ReplaceRange("",false);
                }
                return true;
            }
            return false;
        }

        void Palette()
        {
            var pop=new Popup {PlacementTarget=ColorAnchor, Placement=PlacementMode.Top, StaysOpen=false, AllowsTransparency=true};
            var panel=new StackPanel();
            string[] names={"红色","橙色","黄色","绿色","青色","蓝色","紫色","粉色","清除"};
            string[] labels={"文字颜色","文字底色","整行高亮"};
            string[] layers={"ink","marker","row"};
            for(int i=0;i<3;i++) {
                string layer=layers[i];
                panel.Children.Add(new TextBlock {Text=labels[i],Foreground=(Brush)Resources[TextKey],Margin=new Thickness(4,6,0,3)});
                var stack=new StackPanel {Orientation=Orientation.Horizontal};
                for(int j=0;j<=8;j++) {
                    int tone=j==8?-1:j;
                    var face=new Border {Width=22,Height=22,CornerRadius=new CornerRadius(6),BorderThickness=new Thickness(1),
                        BorderBrush=(Brush)Resources[EdgeKey],Background=tone<0?Brushes.Transparent:Ink(tone,i*2)};
                    if(tone<0) face.Child=new TextBlock{Text="╱",HorizontalAlignment=HorizontalAlignment.Center,VerticalAlignment=VerticalAlignment.Center};
                    var b=ToolButton("swatch",face,labels[i]+" · "+names[j]);
                    b.Click+=(s,e)=>{pop.IsOpen=false;Format(layer,tone);};
                    stack.Children.Add(b);
                }
                panel.Children.Add(stack);
            }
            pop.Child=new Border {Child=panel,Background=dark?InkBackground():Brushes.White, Padding=new Thickness(9),
                BorderBrush=(Brush)Resources[EdgeKey],BorderThickness=new Thickness(1),CornerRadius=new CornerRadius(12)};
            pop.IsOpen=true;
        }
        static Brush InkBackground() => new SolidColorBrush(Color.FromRgb(54,67,77));
    }
}
