# What a purchase is for, where the shop's name alone settles it. Looked up
# before a model is asked: it is instant, free and the same every time.
#
# Names come from bank statements, so they carry cities, order numbers and
# terminal codes ("Glovo*12SEP VSTJP1AL*BARCELONA", "MOSCOW\MIRATORG 320").
# The first rule that fits wins, so the narrower ones come first. The keys are
# Category::Directory's.
module Category::KnownMerchants
  RULES = [
    [ "delivery", /\bglovo|just ?eat|uber ?\*? ?eats|deliveroo|too good to go|\bwolt\b|yandex[ .*]*eda\b|яндекс[ .]*еда|delivery club|yandex 5814|самокат|samokat|кухня на районе/i ],
    [ "tobacco", /estanco|tabac|tabak|табак|\bvape|вейп|expendedur/i ],
    [ "insurance", /страхов|\bseguros?\b|insurance|\bmapfre\b|sanitas|adeslas/i ],
    [ "loan_payments", /погашени[ея] (?:просроченн\S+ )?(?:процентов|основного долга|долга|кредита|штрафов)|досрочное погашение/i ],
    [ "fees", /комисси|налог на обмен|transaction tax|\bfee\b|плата за доставку карты|обслуживание карты/i ],
    [ "taxes", /gosuslugi|госуслуги|\bГАИ\b|штраф|\bУФК\b|agencia tributaria|\bнпд\b/i ],
    [ "entertainment", /лотере|playstation|\bsteam\b|nintendo|xbox|ticketmaster|kinepolis|\bcine|кинотеатр|roig arena/i ],
    [ "subscriptions", /spotify|netflix|\bokko\b|y\.?m ?okko|kinopoisk|кинопоиск|yandex plus|yandex 5815|яндекс[ .]*плюс|\bclaude\b|anthropic|openai|chatgpt|midjourney|ovhcloud|\bovh\b|beget|бегет|timeweb|hetzner|digitalocean|github|notion|icloud|apple\.com|\Aapple\z|google (?:one|play|storage)|youtube/i ],
    [ "groceries", /carrefour|\bexp(?:sanmiguel|germa)|mercadona|\bconsum\b|coaliment|\blidl\b|\baldi\b|supercor|alcampo|eroski|\bdia\b(?! de)|masymas|easy[- ]?day|valen market|frutas|verduler|panader|supermercad|mercado central|пят[её]рочка|pyaterochka|агроторг|магнит|\bmagnit\b|перекр[её]сток|perekrestok|вкусвилл|vkusvill|мираторг|miratorg|красное.?белое|krasnoe.?beloe|\bлента\b|ашан|auchan|дикси|\bmigros\b|\bbim\b|carrefoursa/i ],
    [ "food_and_drink", /starbucks|taco bell|burger king|\bbk ?\d{4,}|mcdonald|\bkfc\b|domino'?s|telepizza|pizz|ramen|sushi|kebab|bukowski|cerve[zc]er|craft beer|brewery|\bbar\b|restaurant|cafeter|\bcaf[eé]\b|coffee|кофе|кафе|ресторан|шаурм|вкусно ?-? ?и ?точка|vkusnoitochka|система пбо|drinkit|ostras|salumeria/i ],
    [ "transportation", /\buber\b|cabify|\bbolt\b|freenow|free now|metrovalencia|\bemt\b|blablacar|yandex 4121|yandex go|яндекс[ .]*(?:go|такси)|mos transport|метро|strelkacard|troika|тройка|gazpromneft|газпромнефть|лукойл|lukoil|\bazs\b|\bазс\b|repsol|\bcepsa\b|gasolinera|parking|valenbisi/i ],
    [ "travel", /ryanair|wizz ?air|vueling|iberia(?!n)|easyjet|aeroflot|аэрофлот|pobeda|booking\.com|airbnb|\bhotel|hostel|\bomio\b|\brenfe\b|ouigo|\biryo\b|aviasales|ржд|flixbus/i ],
    [ "utilities", /iberdrola|endesa|naturgy|totalenergies|aguas de|\bdigi\b|\borange\b|vodafone|movistar|lowi\b|\bt2\b|\bтеле2|\bмтс\b|мегафон|megafon|билайн|beeline/i ],
    [ "healthcare", /farmacia|аптек|apteka|clinica|cl[ií]nica|hospital|dental|стоматолог|\bклиник/i ],
    [ "personal_care", /peluquer|barber|барбер|парикмахер|\bsephora\b|\bdruni\b|primor/i ],
    [ "sports_and_fitness", /\bgym\b|gimnasio|basic-?fit|fitness|decathlon|фитнес/i ],
    [ "home_improvement", /\bikea\b|leroy merlin|леруа|\bbricomart\b|zara home/i ],
    [ "gifts_and_donations", /flowwow|цвет(?:ы|очн)|floristeria|articulos de regalo/i ],
    [ "shopping", /\bozon\b|wildberries|\bamazon\b|aliexpress|\bzara\b|\bh&m\b|uniqlo|carhartt|primark|el corte ingles|media ?markt|\bfnac\b|глория джинс|pccomponentes/i ]
  ].freeze

  # A transfer to a person is named after them; what it is for stands in the
  # payment's purpose. Kept apart from the shops, because a purpose also
  # mentions fees, cards and addresses that say nothing about it.
  PURPOSES = [
    [ "rent", /\balquil(?!\S*\s+(?:de\s+)?(?:coche|veh|moto))|аренд[аыуе]\s*(?!авто|маш)|\b(?:monthly|flat|apartment|house) rent\b|\brent for\b/i ]
  ].freeze

  # @param details [String, nil] the payment's purpose and whatever else the
  #   bank printed with it
  # @return [String, nil] a Category::Directory key
  def self.key_for(name, details = nil)
    match(PURPOSES, "#{name} #{details}") || match(RULES, name.to_s)
  end

  def self.match(rules, text)
    rules.find { |_key, pattern| text.match?(pattern) }&.first
  end
  private_class_method :match
end
