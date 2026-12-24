# frozen_string_literal: true

require_relative 'solid_helper'

# Text, tables from files, items in and out of lists, and colours as numbers.
class TextToolsTest < Minitest::Test
  include SolidHelper

  def refused(like, &) = assert_match(like, assert_raises(CricketError, &).message)
  def table(bytes, name = 'a.csv') = TableFile.read(bytes, name)['rows']

  # Through a real recipe, because the table is kept as it is.
  def from_file(**inputs)
    r = Evaluator.new.run(Graph.load('nodes' => [{ id: 't', type: 'table_file', inputs: inputs }]))
    raise CricketError, r.errors['t'] if r.errors.any?

    @warnings = r.warnings['t'].to_a
    r.values['t']
  end

  # ---- text --------------------------------------------------------------------------

  def test_split_and_join
    assert_equal %w[a b c], node('split_text', text: 'a, b ,c')
    assert_equal ['a', ' b ', 'c'], node('split_text', text: 'a, b ,c', trim: false)
    assert_equal ['a', '', 'c', ''], node('split_text', text: 'a,,c,')
    assert_equal %w[a c], node('split_text', text: 'a,,c,', skip_empty: true)
    assert_equal %w[one two], node('split_text', text: "one\r\ntwo", by: 'lines')
    assert_equal %w[one two], node('split_text', text: "one\ntwo", separator: '\n')
    assert_equal ['a', '', 'b'], node('split_text', text: 'a  b', separator: ' ')
    assert_equal ['x.*y', 'z'], node('split_text', text: 'x.*y|z', separator: '|')
    assert_equal ['é', ' ', '👩‍👧'], node('split_text', text: 'é 👩‍👧', by: 'letters')
    assert_equal [%w[a b], %w[c]], node('split_text', text: ['a,b', 'c'])
    refused(/Give the separator/) { node('split_text', text: 'a', separator: '') }

    assert_equal 'a, 1.5, 2', node('join_text', list: ['a', 1.5, 2])
    assert_equal "a\nb", node('join_text', list: %w[a b], separator: '\n')
    assert_equal %w[a-b c-d], node('join_text', list: [%w[a b], %w[c d]], separator: '-')
    assert_equal '', node('join_text', list: [])
    text = 'one;two;;three'
    assert_equal text, node('join_text', list: node('split_text', text: text, separator: ';'), separator: ';')
  end

  def test_replace
    assert_equal({ text: 'x-x', found: 2 }, node('replace_text', text: 'ab-ab', find: 'ab', replace: 'x'))
    assert_equal 0, node('replace_text', text: 'Oak oak', find: 'OAK', replace: 'ash')[:found]
    assert_equal 'ash ash', node('replace_text', text: 'Oak oak', find: 'OAK', replace: 'ash', ignore_capitals: true)[:text]
    assert_equal 'a\\0\\1b', node('replace_text', text: 'a.b', find: '.', replace: '\\0\\1')[:text], 'no patterns'
    assert_equal 'a\\0b', node('replace_text', text: 'a(b', find: '(', replace: '\\0', ignore_capitals: true)[:text]
    { 'ALL CAPITALS' => "L'ÉTÉ BIG OAK", 'small letters' => "l'été big oak", 'First letter' => "L'été big oak", 'Every Word' => "L'été Big Oak", 'as they are' => "l'Été big OAK" }.each do |way, want|
      assert_equal want, node('replace_text', text: "l'Été big OAK", capitals: way)[:text]
    end
    refused(/letters/) { node('replace_text', text: 'a' * 5000, find: 'a', replace: 'b' * 5000) }
  end

  NUMBERS = {
    '1,250.5' => 1250.5, '1.250,5' => 1250.5, '12 mm' => 12, '3/4' => 0.75, '1 3/4"' => 1.75, '1-3/4' => 1.75, '-3/4' => -0.75, '2½' => 2.5, '1,5' => 1.5, '0,250' => 0.25,
    '1,250,300' => 1_250_300, '1.250.300,75' => 1_250_300.75, "1'250.5" => 1250.5, "1\u00A0250,5" => 1250.5, '12 300' => 12_300, '€ 12,50' => 12.5, '12,50 €' => 12.5, '45°' => 45, '20%' => 20,
    '-.5' => -0.5, '+7' => 7, "\u22123" => -3, '1e3' => 1000, '1.5E-3 m' => 0.0015, '12.' => 12, '5 m2' => 5, '7850 kg/m3' => 7850, '3 sq ft' => 3, '6 pcs.' => 6, ' 8 ' => 8, '1234,567' => 1234.567
  }.freeze
  NOT = ['', ' ', 'abc', 'No. 5', '2026-12-24', '24.12.2026', '3/4/2026', '12:30', '12 x 30', '12x30', '2x2', '1/0', '1,25,3', '1.2.3', '20-30', '1e999', "12'6\"", '0x1F', '--5', '1 23 456', '12 North Street', '#DIV/0!', '9' * 80].freeze

  def test_numbers_in_text
    NUMBERS.each { |t, v| assert_equal v, node('text_to_number', text: t)[:number], t }
    # Where both are possible the setting decides, and only there.
    NUMBERS.each { |t, v| assert_equal v, node('text_to_number', text: t, decimal: 'comma')[:number], t }
    { '1,250' => [1250, 1.25], '1.250' => [1.25, 1250], '-12,500 mm' => [-12_500, -12.5] }.each do |t, (point, comma)|
      assert_equal point, node('text_to_number', text: t)[:number], t
      assert_equal comma, node('text_to_number', text: t, decimal: 'comma')[:number], t
    end
    NOT.each { |t| assert_nil node('text_to_number', text: t)[:number], t }
  end

  def test_what_is_not_a_number
    o = node('text_to_number', text: [['5 mm', 'x'], [7.123456, '']])
    assert_equal [[5, nil], [7.123456, nil]], o[:number]
    assert_equal [['mm', ''], ['', '']], o[:unit]
    assert_equal [[true, false], [true, false]], o[:is_number]
    assert_match(/2 of 4 are not a number: 'x', an empty text/, @warnings.join)
    assert_equal [0, 5], node('text_to_number', text: %w[x 5], otherwise: 0)[:number]
    node('text_to_number', text: ['1,250', '1,5'])
    assert_match(/'1,250' was read as 1250, but '1,5' has a comma/, @warnings.join)
    node('text_to_number', text: ['1,250', '1,5'], decimal: 'comma')
    assert_empty @warnings
  end

  # ---- lists -------------------------------------------------------------------------

  def test_insert
    l = %w[a b c]
    assert_equal %w[x a b c], node('insert_item', list: l, values: ['x'])
    assert_equal %w[a x b c], node('insert_item', list: l, values: ['x'], index: [1])
    assert_equal %w[a b c x], node('insert_item', list: l, values: ['x'], index: [3])
    assert_equal %w[a b c x], node('insert_item', list: l, values: ['x'], index: [9999])
    assert_equal %w[a b x c], node('insert_item', list: l, values: ['x'], index: [-1])
    assert_equal %w[a x y b c], node('insert_item', list: l, values: %w[x y], index: [1])
    assert_equal %w[x a b x c], node('insert_item', list: l, values: ['x'], index: [0, 2])
    assert_equal %w[y a b x c], node('insert_item', list: l, values: %w[x y], index: [2, 0])
    assert_equal [%w[a x], %w[b x c]], node('insert_item', list: [%w[a], %w[b c]], values: ['x'], index: [1])
    assert_equal ['x'], node('insert_item', list: [], values: ['x'], index: [4])
    refused(/Position has 2 values/) { node('insert_item', list: l, values: %w[x y z], index: [0, 1]) }
  end

  def test_remove
    l = %w[a b c d]
    assert_equal({ list: %w[b c d], removed: %w[a] }, node('remove_item', list: l))
    assert_equal({ list: %w[b c], removed: %w[a d] }, node('remove_item', list: l, index: [-1, 0, 3]))
    assert_equal %w[b], node('remove_item', list: l, index: [5])[:removed]
    assert_equal({ list: [%w[b], %w[d]], removed: [%w[a], %w[c]] }, node('remove_item', list: [%w[a b], %w[c d]]))
    refused(/no item 5/) { node('remove_item', list: l, index: [5], wrap: false) }
    refused(/empty/) { node('remove_item', list: []) }
    r = Random.new(2)
    50.times do
      n = r.rand(1..9)
      list = (0...n).to_a
      at = r.rand(0...n)
      o = node('remove_item', list: list, index: [at])
      assert_equal list, node('insert_item', list: o[:list], values: o[:removed], index: [at]), 'putting it back'
    end
  end

  def test_compare
    o = node('compare_lists', a: [1, 2, 2, 3.001, 9], b: [3, 5, 2, 5])
    assert_equal({ both: [2, 3.001], only_a: [1, 9], only_b: [5], either: [1, 2, 3.001, 9, 5], position: [nil, 2, 2, 0, nil], found: [false, true, true, true, false] }, o)
    assert_equal [2], node('compare_lists', a: [1, 2, 2, 3.001, 9], b: [3, 5, 2, 5], tolerance: 0)[:both]
    assert_equal %w[b], node('compare_lists', a: %w[a b], b: %w[b B])[:both]
    assert_equal [], node('compare_lists', a: ['1'], b: [1, 2])[:both]
    o = node('compare_lists', a: [V3[0, 0, 0], V3[10, 0, 0]], b: [V3[10, 0.005, 0], V3[10, 0.001, 0]])
    assert_equal [nil, 1], o[:position], 'the nearest'
    assert_equal [V3[0, 0, 0]], o[:only_a]
    assert_equal [[1], [4]], node('compare_lists', a: [[1, 2], [3, 4]], b: [[1], [4]])[:both]
    assert_equal [], node('compare_lists', a: [], b: [])[:either]
  end

  def test_compare_against_trying_every_pair
    r = Random.new(8)
    [->(v) { v }, ->(v) { V3[v, (v * 3) % 2, -v] }].each do |make|
      20.times do
        tol = r.rand * 0.5
        a, b = Array.new(2) { Array.new(60) { make.(r.rand(-10.0..10.0)) } }
        far = ->(x, y) { x.is_a?(V3) ? x.distance(y) : (x - y).abs }
        want = a.map { |x| k = (0...b.size).min_by { |j| far.(x, b[j]) }; far.(x, b[k]) <= tol ? k : nil }
        assert_equal want, node('compare_lists', a: a, b: b, tolerance: tol)[:position]
      end
    end
    many = Array.new(20_000) { |k| V3[k % 100, k / 100, 0] }
    assert_operator ms { node('compare_lists', a: many, b: many.reverse) }, :<, 4000
  end

  # ---- tables ------------------------------------------------------------------------

  def test_text_files
    want = [%w[Name Größe], ['Oak, old', '1,5'], ['', '2']]
    { ';' => "Name;Größe\n\"Oak, old\";1,5\n;2\n", ',' => "Name,Größe\r\n\"Oak, old\",\"1,5\"\r\n\r\n,2", "\t" => "Name\tGröße\rOak, old\t1,5\r\t2", '|' => "Name|Größe\nOak, old|1,5\n|2" }.each_value do |t|
      assert_equal want, table(t)
      assert_equal want, table("\uFEFF#{t}")
      assert_equal want, table(t.encode('Windows-1252'))
      %w[UTF-16LE UTF-16BE].each { |e| [t, "\uFEFF#{t}"].each { |x| assert_equal want, table(x.encode(e)) } }
    end
    assert_equal [%w[a 1,5], %w[b 2,5]], table("sep=;\na;1,5\nb;2,5")
    assert_equal [["two\nlines", 'say "hi"'], %w[x y]], table("\"two\r\nlines\",\"say \"\"hi\"\"\"\nx,y")
    assert_equal [['pipe', '3/4" thick'], %w[rod 2]], table("pipe,3/4\" thick\nrod,2")
    assert_equal [%w[one], %w[two]], table("one\ntwo")
    assert_equal [%w[a b], ['c']], table(",,\n,a,b\n,,\n,c,\n"), 'empty rows and columns round it are left out'
  end

  def test_files_that_are_refused
    { '' => /empty/, " \n ;;" => /nothing in it/, "\xD0\xCF\x11\xE0\0\0\0".b => /old Excel file/, '%PDF-1.7' => /not a table/, "a\0\1\2\0\0\0b" => /not a table/,
      '<html><table>' => /web page/, "PK\x03\x04 and then nothing" => /damaged/, "a,b\n" * 10_001 => /At most 20000 cells/, ('x' * 2_000_001) => /too much text/ }.each do |bytes, like|
      refused(like) { TableFile.read(bytes, 'a.xls') }
    end
  end

  # A .zip as Excel writes it, made without any library.
  def zip(parts)
    body = +''.b
    list = +''.b
    parts.each do |name, text|
      z = Zlib::Deflate.new(9, -Zlib::MAX_WBITS)
      data = z.deflate(text.b, Zlib::FINISH)
      about = [20, 0, 8, 0, 0, Zlib.crc32(text), data.bytesize, text.bytesize, name.bytesize, 0].pack('vvvvvVVVvv')
      list << "PK\x01\x02".b << [20].pack('v') << about << [0, 0, 0, 0, body.bytesize].pack('vvvVV') << name.b
      body << "PK\x03\x04".b << about << name.b << data
    end
    body + list + "PK\x05\x06".b + [0, 0, parts.size, parts.size, list.bytesize, body.bytesize, 0].pack('vvvvVVv')
  end

  def book(sheet, strings: '<sst/>', formats: '', styles: '', second: nil)
    rel = ->(l) { "<Relationships>#{l.map { |id, type, to| %(<Relationship Id="#{id}" Type="http://x/#{type}" Target="#{to}"/>) }.join}</Relationships>" }
    zip('_rels/.rels' => rel.([%w[a officeDocument xl/workbook.xml]]),
        'xl/workbook.xml' => %(<?xml version="1.0"?><workbook><sheets>#{second}<sheet name="Parts &amp; co" sheetId="1" r:id="r1"/></sheets></workbook>),
        'xl/_rels/workbook.xml.rels' => rel.([%w[r1 worksheet worksheets/sheet1.xml], %w[r2 sharedStrings sharedStrings.xml], %w[r3 styles styles.xml], %w[r4 worksheet /xl/worksheets/sheet1.xml]]),
        'xl/sharedStrings.xml' => strings,
        'xl/styles.xml' => "<styleSheet><numFmts>#{formats}</numFmts><cellStyleXfs><xf numFmtId=\"14\"/></cellStyleXfs><cellXfs><xf numFmtId=\"0\"/>#{styles}</cellXfs></styleSheet>",
        'xl/worksheets/sheet1.xml' => "<worksheet><sheetData>#{sheet}</sheetData></worksheet>")
  end

  def test_workbook
    v = TableFile.read(book(<<~XML, strings: '<sst><si><t>zero</t></si><si><r><t>a</t></r><r><t> &lt;b&gt;&#8364;</t></r><rPh><t>no</t></rPh></si></sst>'), 'a.xlsx')
      <row r="3"><c r="B3" t="s"><v>1</v></c><c r="D3" t="inlineStr"><is><t>in_x0041_</t></is></c></row>
      <row r="5"><c r="B5"><v>0.30000000000000004</v></c><c r="C5" t="b"><v>1</v></c><c r="D5" t="str"><f>x</f><v>made</v></c><c t="e"><v>#N/A</v></c></row>
      <row r="6"><c r="AB6" s="0"/><c r="B6"><f>1+1</f></c><c r="C6"><f>1+1</f><v>2</v></c></row>
    XML
    assert_equal [['a <b>€', '', 'inA'], ['0.3', 'TRUE', 'made', '#N/A'], ['', '2']], v['rows']
    assert_equal ['Parts & co', 1], v.values_at('sheet', 'sheets')
    assert_match(/One formula has no saved result/, v['note'])
    assert_equal v, JSON.parse(JSON.generate(v)), 'fits in a recipe'
    hidden = book('<row><c><v>1</v></c></row>', second: '<sheet name="Old" sheetId="2" state="hidden" r:id="r4"/>')
    assert_equal 'Parts & co', TableFile.read(hidden, 'a.xlsx')['sheet']
  end

  def test_dates_in_a_workbook
    formats = '<numFmt numFmtId="164" formatCode="[$-409]d\ mmm\ yyyy;@"/><numFmt numFmtId="165" formatCode="[h]:mm"/><numFmt numFmtId="166" formatCode="0 &quot;days&quot;"/><numFmt numFmtId="167" formatCode="[Red]0.00_d"/>'
    cases = [[14, 46_380, '2026-12-24'], [22, 46_380.604166666664, '2026-12-24 14:30'], [20, 0.25, '06:00'], [164, 60, '1900-02-29'], [164, 59, '1900-02-28'], [164, 61, '1900-03-01'], [164, 1, '1900-01-01'],
             [165, 1.260416666666667, '30:15'], [166, 5, '5'], [167, 12.5, '12.5'], [0, 46_380, '46380'], [14, -5, '-5'], [14, 36_584, '2000-02-28']]
    cells = cases.each_with_index.map { |(_, v, _), k| "<row><c s=\"#{k + 1}\"><v>#{v}</v></c></row>" }.join
    got = table(book(cells, formats: formats, styles: cases.map { |id, *| "<xf numFmtId=\"#{id}\"/>" }.join), 'a.xlsx')
    assert_equal cases.map { |c| [c[2]] }, got
  end

  def test_hostile_workbooks
    one = '<row><c t="s"><v>0</v></c></row>'
    refused(/unpacks to more than/) { table(book("#{one}#{' ' * 70_000_000}"), 'a.xlsx') }
    refused(/damaged/) { table(book(one, strings: '<!DOCTYPE x [<!ENTITY a SYSTEM "file:///c:/x">]><sst><si><t>&a;</t></si></sst>'), 'a.xlsx') }
    assert_equal [['&a;']], table(book(one, strings: '<sst><si><t>&a;</t></si></sst>'), 'a.xlsx'), 'an unknown entity stays text'
    refused(/At most 20000 cells/) { table(book("<row>#{'<c><v>1</v></c>' * 10}</row>" * 2001), 'a.xlsx') }
    refused(/2 rows and 16384 columns/) { table(book('<row><c r="A1"><v>1</v></c></row><row r="1048576"><c r="XFD1048576"><v>1</v></c></row>'), 'a.xlsx') }
    refused(/too much/) { table(book('<row><c t="s"><v>0</v></c></row>' * 100, strings: "<sst><si><t>#{'x' * 1_000_000}</t></si></sst>"), 'a.xlsx') }
    good = book(one)
    refused(/damaged/) { table(good[0, good.size / 2], 'a.xlsx') }
    refused(/not an Excel workbook/) { table(zip('content.xml' => '<a/>'), 'a.ods') }
    locked = good.gsub("PK\x01\x02\x14\0\x14\0\0".b, "PK\x01\x02\x14\0\x14\0\1".b)
    refused(/password/) { table(locked, 'a.xlsx') }
    r = Random.new(4)
    300.times do
      s = good.dup
      3.times { s.setbyte(r.rand(s.bytesize), r.rand(256)) }
      TableFile.read(s, 'a.xlsx')
    rescue CricketError
      next
    end
  end

  def test_table_node
    o = from_file
    assert_match(/sample/, @warnings.join)
    assert_equal [5, 5], o.values_at(:row_count, :column_count)
    assert_equal o[:rows].transpose, o[:columns]

    data = { 'rows' => [['Parts list'], ['Name', '', 'W'], ['a', 1.5, nil], ['b']], 'note' => 'Look here' }
    o = from_file(data: data, skip: 1)
    assert_equal ['Look here'], @warnings
    assert_equal({ headings: %w[Name B W], rows: [['a', '1.5', ''], ['b', '', '']], columns: [%w[a b], ['1.5', ''], ['', '']], row_count: 2, column_count: 3 }, o)
    assert_equal %w[A B C], from_file(data: data, heading: false)[:headings]
    assert_equal %w[x y], from_file(data: "x;y\n1;2")[:headings]
    assert_equal 5, from_file(data: '(kept: the table that is in the component)')[:row_count]
    refused(/leaves no rows/) { from_file(data: data, skip: 9) }
    [5, [1, 2], [[1, [2]]], { 'rows' => { 'a' => 1 } }].each { |d| refused(/list of rows/) { from_file(data: d) } }
    refused(/At most 20000/) { from_file(data: Array.new(20_001) { ['a'] }) }
    assert_equal %w[A Z AA AZ BA XFD], [0, 25, 26, 51, 52, 16_383].map { |k| TableFile.letters(k) }
  end

  def test_table_in_a_recipe
    rows = [['@a.b', 'Length'], ['@x', '1,5 m'], ['y', '12,25 m'], ['z', '-']]
    g = Graph.load('nodes' => [{ id: 't', type: 'table_file', inputs: { data: { rows: rows } } },
                               { id: 'c', type: 'table_column', inputs: { rows: '@t.rows', headings: '@t.headings', column: 'LENGTH' } }])
    r = Evaluator.new.run(Graph.load(g.to_json))
    assert_empty r.errors
    assert_equal [1.5, 12.25, nil], r.values['c'][:numbers]
    assert_equal ['@x', 'y', 'z'], r.values['t'][:columns][0]
    assert_match(/1 of 3 is not a number: '-'/, r.warnings['c'].join)
  end

  def test_column
    rows = [['a', '1', '1,250'], ['b', '2', '3,5']]
    heads = ['Name', '7', 'Wide']
    get = ->(c, **more) { node('table_column', rows: rows, headings: heads, column: c, **more) }
    assert_equal({ text: %w[a b], numbers: [nil, nil] }, get.('name'))
    assert_empty @warnings, 'a column of words is no mistake'
    assert_equal [1, 2], get.(7)[:numbers], 'a heading goes before a number'
    assert_equal [1, 2], get.(1)[:numbers]
    assert_equal [1.25, 3.5], get.(-1, decimal: 'comma')[:numbers]
    assert_equal [%w[a b], %w[1 2]], get.(%w[Name 1])[:text]
    refused(/no column 'x'. The table has 3.*Name, 7, Wide/) { get.('x') }
    refused(/no column '3'/) { get.(3) }
    assert_equal [5, 0], node('table_column', rows: [['5'], [nil]], otherwise: 0)[:numbers]
    node('table_column', rows: [%w[1 2]], headings: %w[a A], column: 'a')
    assert_match(/2 columns are called/, @warnings.join)
  end

  # ---- colours -----------------------------------------------------------------------

  def test_colours
    hsl = ->(h, s, l) { node('colour_from_numbers', from: 'hue, strength, lightness', hue: h, strength: s, lightness: l) }
    { [0, 100, 50] => '#ff0000', [120, 100, 50] => '#00ff00', [240, 100, 50] => '#0000ff', [60, 100, 50] => '#ffff00', [-60, 100, 50] => '#ff00ff', [360, 100, 25] => '#800000',
      [77, 0, 50] => '#808080', [77, 50, 0] => '#000000', [77, 50, 100] => '#ffffff', [30, 100, 50] => '#ff8000' }.each { |c, want| assert_equal want, hsl.(*c), c.inspect }
    assert_equal '#0180ff', node('colour_from_numbers', red: 1, green: 127.6, blue: 255)
    refused(/at most 255/) { node('colour_from_numbers', red: 256) }

    assert_equal({ red: 255, green: 128, blue: 0, hue: 30, strength: 100, lightness: 50 }, node('colour_to_numbers', colour: '#ff8000').transform_values(&:round))
    assert_equal [128, 128, 128, 0.0, 0.0], node('colour_to_numbers', colour: 'grey').values.first(5)
    assert_equal 176, node('colour_to_numbers', colour: node('material', colour: '#b08d57'))[:red]
    refused(/not a colour/) { node('colour_to_numbers', colour: 'Brass') }
    r = Random.new(1)
    2000.times do
      c = format('#%06x', r.rand(0x1000000))
      o = node('colour_to_numbers', colour: c)
      assert_equal c, node('colour_from_numbers', **o.slice(:red, :green, :blue))
      assert_equal c, hsl.(o[:hue], o[:strength], o[:lightness])
    end
  end

  def test_numbers_of_excel_stay_the_same_with_a_decimal_comma
    [1.125, -12.375, 999.001, 0.125, 1.5].each do |v|
      assert_in_delta v, Cricket::TextTools.number(Cricket::TableFile.number(v), 'comma').number, 1e-9
    end
  end
end
