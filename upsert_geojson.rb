#!/usr/bin/env ruby
# -*- coding: utf-8 -*-

require 'yaml'
require 'json'
require 'cgi'

if ARGV.length != 1
  puts "Usage: ./upsert_geojson.rb MINKEI_TARGET"
  puts " e.g.: ./upsert_geojson.rb takadanobaba"
  puts "       This above fetches Takadanobaba's geojson data to generate 馬場経マップ"
  puts ""
  exit(1)
end

GIVEN_AREA    = ARGV[0].downcase
TARGETS_YAML  = '_data/maps.yml'
ALLOWED_AREAS = YAML.unsafe_load_file(TARGETS_YAML, symbolize_names: true)
unless ALLOWED_AREAS.map{|h| h[:id]}.include? GIVEN_AREA
  puts "Sorry, the given area '#{GIVEN_AREA}' is not allowed to aggregate."
  puts "ALLOED_AREAS: " + ALLOWED_AREAS.map{|h| h[:id]}.join(', ')
  puts ""
  exit(1)
end
TARGET_AREA  = ALLOWED_AREAS.select{|area| area[:id] == GIVEN_AREA }.first

MARKERS_YAML = "_data/#{TARGET_AREA[:id]}.yml"
unless File.exist? MARKERS_YAML
  puts "No File Found: #{MARKERS_YAML}"
  puts "Did you exec? `$ ./upsert_markers.rb #{TARGET_AREA[:id]}`"
  puts
  exit(1)
end

marker_data = YAML.unsafe_load_file(MARKERS_YAML, symbolize_names: true)

# 記事に関連する YouTube の回（例: 馬場経ラジオ）があれば、マーカーの説明に足す
RADIO_YAML   = "_data/#{TARGET_AREA[:id]}_radio.yml"
radio_videos = Hash.new { |h, k| h[k] = [] }
if File.exist? RADIO_YAML
  YAML.unsafe_load_file(RADIO_YAML, symbolize_names: true).each do |video|
    video[:articles].each { |id| radio_videos[id] << video }
  end
end

# ポップアップでは「ラジオで聴く」の札が付くので、題名の定型部分を省く
def short_radio_title(title)
  reader = title[/（朗読：[^）]+）\z/]
  return "記事の朗読#{reader}" if reader

  title.sub(/【#?馬場経ラジオ】/, '').sub('今宵もゆるりと高田馬場から雑談', '雑談').strip
end

def article_description(marker, videos)
  description = <<~DESCRIPTION
    <a target='_blank' rel='noopener' href='#{marker[:link]}'>
      <img src='#{marker[:image]}' alt='#{marker[:title]}' width='100%' loading='lazy' />
    </a>
    <a target='_blank' rel='noopener' href='#{marker[:link]}'>#{marker[:title]}</a>
    <small>（#{marker[:date]}）</small>
    DESCRIPTION

  # ラジオの回がある記事は、記事（📰）とラジオ（🎙️・サムネイル付き）を見た目で分ける。
  # 見た目は _layouts/map.html の .lm-* で定める
  unless videos.empty?
    description = "<div class='lm-article'><span class='lm-label lm-label-article'>📰 記事を読む</span>#{description}</div>"
    videos.each do |video|
      description += <<~RADIO
        <a class='lm-radio' target='_blank' rel='noopener' href='https://www.youtube.com/watch?v=#{video[:video]}'>
        <span class='lm-thumb'><img src='https://i.ytimg.com/vi/#{video[:video]}/mqdefault.jpg' alt='' loading='lazy' /><span class='lm-play'>▶</span></span>
        <span class='lm-radio-body'><span class='lm-label lm-label-radio'>🎙️ ラジオで聴く</span><span class='lm-radio-title'>#{CGI.escapeHTML short_radio_title(video[:title])}</span></span>
        </a>
        RADIO
    end
  end

  description.gsub("\n  ", '').gsub("\n", '')
end

# 同じ座標の記事は位置をずらさず、ひとつのポップアップに掲載順でまとめる。
locations = marker_data.reject { |m| m[:title].chomp == '404_Not_Found' }
                       .group_by { |m| [m[:lng], m[:lat]] }
features = locations.map do |coordinates, markers|
  articles = markers.map { |marker| article_description(marker, radio_videos[marker[:id]]) }
  description = if articles.one?
    articles.first
  else
    label = "この場所の記事（#{articles.size}件）"
    stories = articles.map { |article| "<article>#{article}</article>" }.join
    "<strong>#{label}</strong><div class='lm-stories' tabindex='0' role='region' aria-label='#{label}'>#{stories}</div>"
  end

  {
    type: "Feature",
    geometry: {
      type: "Point",
      coordinates: coordinates,
    },
    properties: {
      'marker-size'   => 'small',
      #'marker-size'   => 'medium',
      'marker-symbol' => 'minkei',
      #'marker-color'  => 'rgba(45, 105, 176, 0.7)', # Minkei Blue
      'marker-color' => 'rgba(237, 208, 70, 0.8)',   # Minkei Yellow
      description: description,
    }
  }
end

geojson = {
  "type": "FeatureCollection",
  "features": features
}

# Generate both minimized and pretty-formated GeoJSON files
File.open("public/#{TARGET_AREA[:id]}.min.geojson", 'w'){ |f| JSON.dump(geojson, f) }
File.open("public/#{TARGET_AREA[:id]}.geojson",     "w"){ |f| f.write(JSON.pretty_generate geojson) }
puts "Generated: public/#{TARGET_AREA[:id]}[.min].geojson"
