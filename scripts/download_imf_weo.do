version 18
clear all
set more off

local logdir "~/Codes/weo/logs"
local outdir "~/Dropbox/data/data/IMF"
capture mkdir "`logdir'"
capture mkdir "~/Dropbox/data"
capture mkdir "~/Dropbox/data/data"
capture mkdir "`outdir'"

capture log close
log using "`logdir'/download_imf_weo.log", replace text

sdmxuse data IMF, clear dataset(IMF.RES,WEO,9.0.0) dimensions(..A)

rename time year
capture confirm numeric variable year
if _rc {
    destring year, replace
}

capture drop frequency frequency_lbl
rename country countrycode
rename country_lbl country

capture confirm variable value
if _rc {
    capture confirm variable obs_value
    if !_rc {
        rename obs_value value
    }
}

capture confirm numeric variable value
if _rc {
    destring value, replace ignore(",")
}

capture recast str4 countrycode
capture recast str80 country

gen byte eu14_country = ///
    inlist(countrycode, "AUT", "BEL", "DEU", "DNK", "FIN", "FRA", "GRC") | ///
    inlist(countrycode, "IRL", "ITA", "LUX", "NLD", "PRT", "ESP", "SWE")

tempfile base weights eu14_aggregate
save `base', replace

preserve
    keep if eu14_country
    keep countrycode year indicator value
    keep if inlist(indicator, "PPPGDP", "NGDPD", "LP", "LE", "LUR") | ///
        inlist(indicator, "TX", "TXG", "TM", "TMG")
    keep if !missing(value)
    duplicates drop countrycode year indicator, force
    reshape wide value, i(countrycode year) j(indicator) string

    foreach var in valuePPPGDP valueNGDPD valueLP valueLE valueLUR ///
        valueTX valueTXG valueTM valueTMG {
        capture confirm variable `var'
        if _rc {
            gen double `var' = .
        }
    }

    rename valuePPPGDP ppp_gdp
    rename valueNGDPD usd_gdp
    rename valueLP population
    rename valueLE employment
    rename valueLUR unemployment_rate
    rename valueTX exports
    rename valueTXG goods_exports
    rename valueTM imports
    rename valueTMG goods_imports

    egen country_id = group(countrycode)
    tsset country_id year

    gen double labor_force = employment / (1 - unemployment_rate / 100) ///
        if !missing(employment, unemployment_rate) & unemployment_rate < 100
    replace labor_force = population if missing(labor_force)

    gen double lag_usd_gdp1 = L1.usd_gdp
    gen double lag_usd_gdp2 = L2.usd_gdp
    gen double lag_usd_gdp3 = L3.usd_gdp
    egen double usd_gdp_3yr = rowmean(lag_usd_gdp1 lag_usd_gdp2 lag_usd_gdp3)
    replace usd_gdp_3yr = usd_gdp if missing(usd_gdp_3yr)

    gen double export_base = L1.exports
    replace export_base = L1.goods_exports if missing(export_base)
    replace export_base = L1.usd_gdp if missing(export_base)

    gen double import_base = L1.imports
    replace import_base = L1.goods_imports if missing(import_base)
    replace import_base = L1.usd_gdp if missing(import_base)

    bysort year: egen double total_ppp_gdp = total(ppp_gdp)
    bysort year: egen double total_usd_gdp = total(usd_gdp)
    bysort year: egen double total_population = total(population)
    bysort year: egen double total_labor_force = total(labor_force)
    bysort year: egen double total_usd_gdp_3yr = total(usd_gdp_3yr)
    bysort year: egen double total_export_base = total(export_base)
    bysort year: egen double total_import_base = total(import_base)

    gen double w_ppp = ppp_gdp / total_ppp_gdp if total_ppp_gdp > 0
    gen double w_usd = usd_gdp / total_usd_gdp if total_usd_gdp > 0
    gen double w_pop = population / total_population if total_population > 0
    gen double w_labor = labor_force / total_labor_force if total_labor_force > 0
    gen double w_usd_3yr = usd_gdp_3yr / total_usd_gdp_3yr if total_usd_gdp_3yr > 0
    gen double w_export = export_base / total_export_base if total_export_base > 0
    gen double w_import = import_base / total_import_base if total_import_base > 0

    keep countrycode year w_ppp w_usd w_pop w_labor w_usd_3yr w_export w_import
    save `weights', replace
restore

use `base', clear
merge m:1 countrycode year using `weights', keep(master match) nogenerate

keep if eu14_country

gen str64 indicator_upper = upper(indicator)
gen str24 eu14_method = "ppp_weighted"

replace eu14_method = "sum" if inlist(indicator_upper, "NGDPD", "PPPGDP", ///
    "NGDP", "NGDPR", "LP", "LE", "BCA", "PPPSH")
replace eu14_method = "sum" if regexm(indicator_upper, ///
    "^(GGR|GGX|GGXCNL|GGSB|GGXONLB|GGXWDN|GGXWDG)$")
replace eu14_method = "gdp_weighted" if regexm(indicator_upper, ///
    "(_NGDP$|_NGDPD$|_NPGDP$)")
replace eu14_method = "population_weighted" if inlist(indicator_upper, ///
    "NGDPDPC", "NGDPPC", "NGDPRPC", "NGDPRPPPPC", "PPPPC")
replace eu14_method = "labor_weighted" if inlist(indicator_upper, "LUR")
replace eu14_method = "geometric" if regexm(indicator_upper, ///
    "(PCPI.*PCH|PCH.*PCPI|INFL)")
replace eu14_method = "trade_export_weighted" if regexm(indicator_upper, ///
    "^TX.*_RPCH$")
replace eu14_method = "trade_import_weighted" if regexm(indicator_upper, ///
    "^TM.*_RPCH$")
replace eu14_method = "usd_3yr_weighted" if regexm(indicator_upper, ///
    "(EXR|EXCH|XRATE|INTEREST|INT|MONEY|MONETARY)")

gen double eu14_weight = w_ppp
replace eu14_weight = w_usd if eu14_method == "gdp_weighted"
replace eu14_weight = w_pop if eu14_method == "population_weighted"
replace eu14_weight = w_labor if eu14_method == "labor_weighted"
replace eu14_weight = w_usd_3yr if eu14_method == "usd_3yr_weighted"
replace eu14_weight = w_export if eu14_method == "trade_export_weighted"
replace eu14_weight = w_import if eu14_method == "trade_import_weighted"
replace eu14_weight = w_ppp if missing(eu14_weight)

gen byte value_usable = !missing(value) & !missing(eu14_weight)
gen byte geo_usable = value_usable & value > -100

gen double weighted_value = value * eu14_weight if value_usable
gen double geo_component = eu14_weight * ln(1 + value / 100) if geo_usable

bysort indicator year: egen double eu14_weight_coverage = ///
    total(cond(value_usable, eu14_weight, 0))
bysort indicator year: egen double eu14_geo_coverage = ///
    total(cond(geo_usable, eu14_weight, 0))
bysort indicator year: egen double eu14_sum_value = ///
    total(cond(!missing(value), value, 0))
bysort indicator year: egen double eu14_weighted_total = ///
    total(weighted_value)
bysort indicator year: egen double eu14_geo_total = ///
    total(geo_component)

gen double eu14_value = .
replace eu14_value = eu14_sum_value if eu14_method == "sum" & ///
    eu14_weight_coverage >= 0.9
replace eu14_value = eu14_weighted_total / eu14_weight_coverage if ///
    !inlist(eu14_method, "sum", "geometric") & eu14_weight_coverage >= 0.9
replace eu14_value = 100 * (exp(eu14_geo_total / eu14_geo_coverage) - 1) if ///
    eu14_method == "geometric" & eu14_geo_coverage >= 0.9

bysort indicator year (countrycode): keep if _n == 1
replace countrycode = "EU14"
replace country = "EU14 countries excluding the United Kingdom"
replace value = eu14_value

drop eu14_country w_ppp w_usd w_pop w_labor w_usd_3yr w_export w_import ///
    indicator_upper eu14_method eu14_weight value_usable geo_usable ///
    weighted_value geo_component eu14_weight_coverage eu14_geo_coverage ///
    eu14_sum_value eu14_weighted_total eu14_geo_total eu14_value

save `eu14_aggregate', replace

use `base', clear
append using `eu14_aggregate'
drop eu14_country

sort countrycode indicator year
compress
save "`outdir'/weo.dta", replace

log close
