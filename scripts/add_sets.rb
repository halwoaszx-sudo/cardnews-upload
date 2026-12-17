#!/usr/bin/env ruby
# 새로 만든 카드뉴스 세트를 대기 목록 끝에 추가합니다. (맥에서 실행)
# 세트 = caption.md 와 card_01.png, card_02.png ... 가 들어 있는 폴더
# 사용법: ruby scripts/add_sets.rb [--dry]
require 'json'
require 'find'
require 'fileutils'
Encoding.default_external = 'UTF-8'

REPO = File.expand_path('..', __dir__)
BASE = File.expand_path('..', REPO)
ACCOUNT = 'inthegym__official'
DRY = ARGV.include?('--dry')
SKIP_DIRS = [File.basename(REPO), '오늘올릴5개', '짧은캡션']
QUIET_SECONDS = (ENV['QUIET_SECONDS'] || 300).to_i # 아직 만드는 중인 세트는 다음번에

def nfc(s) s.dup.force_encoding('UTF-8').unicode_normalize(:nfc) end
def key(s) nfc(s).gsub(/[[:space:]]/, '') end
def load(name) JSON.parse(File.read(File.join(REPO, 'data', name))) end

queue = load('queue.json')
excluded = load('excluded.json')
known_src = (queue + excluded).map { |e| nfc(e['source']) }
known_name = (queue.map { |e| e['name'] } + load('already_on_feed.json')).map { |n| key(n) }
next_id = queue.map { |e| e['id'].to_i }.max.to_i + 1

dirs = []
Find.find(BASE) do |p|
  next unless File.directory?(p)
  rel = nfc(p[BASE.size..-1].sub(%r{\A/}, ''))
  next if rel.empty?
  Find.prune if File.basename(p).start_with?('.') || SKIP_DIRS.include?(nfc(File.basename(p))) || rel.count('/') > 3
  dirs << [rel, p] if File.file?(File.join(p, 'caption.md'))
end

added = []
dirs.sort_by(&:first).each do |rel, path|
  next if known_src.include?(rel)
  # 다른 계정(브로큰 등) 세트는 받지 않음
  text = nfc(File.read(File.join(path, 'caption.md')))
  next if File.basename(rel).start_with?('youth-') || text.include?('@broken') || !text.include?("@#{ACCOUNT}")
  skip = ->(why) { puts "건너뜀: #{rel} (#{why})" }
  cards = (1..10).map { |n| %w[png jpg jpeg].map { |e| File.join(path, format('card_%02d.%s', n, e)) }.find { |f| File.file?(f) } }.take_while { |f| f }
  files = cards + [File.join(path, 'caption.md')]
  if Time.now - files.map { |f| File.mtime(f) }.max < QUIET_SECONDS then skip.('아직 만드는 중'); next end
  if cards.size < 2 then skip.('이미지가 2장보다 적음'); next end

  name = text[/‘([^’\n]+)’/, 1]
  if name.nil? then skip.('캡션에서 ‘제품명’을 찾지 못함'); next end
  if known_name.include?(key(name)) then skip.("같은 제품이 이미 있음: #{name}"); next end

  caption = text.sub(/\A# 인스타그램 캡션\s*/, '').sub(/^## 본문\s*/, '').sub(/^## 해시태그\s*\n/, '').rstrip + "\n"
  if caption.length > 2200 then skip.("캡션이 너무 김: #{caption.length}자"); next end
  if caption.scan(/#[^ #\n]+/).size > 30 then skip.('해시태그가 30개를 넘음'); next end

  size = IO.popen(['sips', '-g', 'pixelWidth', '-g', 'pixelHeight', *cards], &:read).scan(/pixel(?:Width|Height): (\d+)/).flatten.map(&:to_i).each_slice(2).to_a
  bad = size.size != cards.size || size.any? { |w, h| h.zero? || w.to_f / h < 0.799 || w.to_f / h > 1.92 }
  if bad then skip.("이미지 비율이 맞지 않음: #{size.uniq.inspect}"); next end

  id = format('%03d', next_id)
  unless DRY
    out = File.join(REPO, 'posts', id)
    FileUtils.mkdir_p(out)
    cards.each_with_index do |f, i|
      ok = system('sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '90', f, '--out', File.join(out, "#{i + 1}.jpg"), out: File::NULL, err: File::NULL)
      abort "이미지 변환 실패: #{rel}" unless ok
    end
    File.write(File.join(out, 'caption.txt'), caption)
  end
  added << { 'id' => id, 'name' => name, 'source' => rel }
  known_name << key(name)
  next_id += 1
end

unless DRY || added.empty?
  File.write(File.join(REPO, 'data', 'queue.json'), "[\n" + (queue + added).map { |e| '  ' + JSON.generate(e) }.join(",\n") + "\n]\n")
end
added.each { |e| puts "추가#{DRY ? ' 예정' : ''}: #{e['id']} #{e['name']}  (#{e['source']})" }
puts "새 세트 #{added.size}개"
