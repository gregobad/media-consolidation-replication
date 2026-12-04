## Political donation behavior of ownership groups (Appendix: "Political Donation Behavior of Ownership Groups").
## Produces figures/rr_cand_giving.pdf (donations by executive-board signatories) and
## figures/rr_pac_giving.pdf (donations by conglomerate PACs).
##
## Inputs (all in data/donations/, downloaded from the FEC, https://www.fec.gov/data/):
##   *_check.csv            hand-checked FEC individual contributions matched to officer/director last names
##                          (column `drop` flags false matches). Built from *_messy.csv (raw FEC downloads for
##                          contributors whose employer matches each group; for Sinclair, filtered to the employer
##                          strings flagged in sinclair_employers.csv) by last-name match to boards/.
##   *_pac.csv              FEC disbursement downloads for the Nexstar and Sinclair corporate PACs
##   boards/*.csv           officers and directors by year, hand-collected from SEC filings. The Sinclair 2017
##                          list contains the people on both the 2016 and 2018 lists.
## plus the DIME recipients file (see below), used to identify the party of recipient committees.
##
## Individual donations count only if the donor's last name matches an officer or director of that group in
## the year of the donation.

library(tidyverse)
library(lubridate)
library(humaniformat)   # name parsing; install.packages("humaniformat")

### SET WORKING DIRECTORY HERE
path_to_archive <- "/path/to/replication"
setwd(path_to_archive)
arch <- function(...) file.path(...)

## ---- settings ------------------------------------------------------------------------------
## Last year shown in both figures. Board lists end in 2021, so no individual donation is matched in 2022;
## the PAC figure includes 2022.
last_year <- 2022

party_colours <- c(Democrat = "dodgerblue", Other = "green4", Republican = "red4")

clean_name <- function(x) str_replace_all(x, "[:punct:]", "") %>% str_trim %>% str_squish %>% str_to_upper

parse_board <- function(board, name_col) {
  board %>%
    distinct(.data[[name_col]]) %>%
    pull %>%
    map_df(parse_names) %>%
    mutate(across(c(first_name, middle_name, last_name), clean_name)) %>%
    mutate(first_name = ifelse(str_length(first_name) == 1, middle_name, first_name))
}

## Donations are matched to the board by (last name, year). The board side is reduced to DISTINCT
## (last name, year) pairs first, so board members who share a surname (several Smiths at Sinclair;
## Hilton and Robin Howell at Gray) do not duplicate donations.
board_keys <- function(board, names, name_col, year_col) {
  board %>%
    ungroup %>%
    left_join(names, by = setNames("full_name", name_col)) %>%
    filter(!is.na(last_name)) %>%
    distinct(year = .data[[year_col]], last_name)
}

match_to_board <- function(ind, keys, label) {
  out <- ind %>% semi_join(keys, by = c("contributor_last_name" = "last_name", "year"))
  dropped <- ind %>% anti_join(keys, by = c("contributor_last_name" = "last_name", "year"))
  message(sprintf("%s: kept %d donations ($%s); dropped %d not on the board that year ($%s)",
                  label, nrow(out), format(sum(out$contribution_receipt_amount), big.mark = ","),
                  nrow(dropped), format(sum(dropped$contribution_receipt_amount), big.mark = ",")))
  out
}

# individual donations by boards ------------------------------------------------------------

###### sinclair
sinclair <- map_df(list.files(arch("data/donations/boards"), pattern = "Sinclair", full.names = TRUE), read_csv, show_col_types = FALSE)
sinclair.names <- parse_board(sinclair, "Name")

ind.sinclair <- read_csv(arch("data/donations/sinclair_check.csv"), show_col_types = FALSE) %>%
  filter(is.na(drop)) %>%
  mutate(year = year(ymd(contribution_receipt_date)))

ind.sinclair <- match_to_board(ind.sinclair, board_keys(sinclair, sinclair.names, "Name", "Year"), "sinclair")

###### nexstar
nexstar <- read_csv(arch("data/donations/boards/Cleaned_Nexstar_Officers_and_Directors.csv"), show_col_types = FALSE)
nexstar.names <- parse_board(nexstar, "name")

ind.nexstar <- read_csv(arch("data/donations/nexstar_check.csv"), show_col_types = FALSE) %>%
  filter(is.na(drop)) %>%
  mutate(year = year(ymd(contribution_receipt_date)))

ind.nexstar <- match_to_board(ind.nexstar, board_keys(nexstar, nexstar.names, "name", "year"), "nexstar")

###### gray
gray <- read_csv(arch("data/donations/boards/Updated_Gray_Officers_and_Directors_with_2018.csv"), show_col_types = FALSE)
## The Updated_ file has no 2016 rows (the 2016 block of the 2015-2016 list was entered as 2015);
## add them from Gray_Officers_and_Directors_2016.csv. Duplicated 2015 rows are harmless after distinct().
gray <- bind_rows(gray, read_csv(arch("data/donations/boards/Gray_Officers_and_Directors_2016.csv"), show_col_types = FALSE))
gray.names <- parse_board(gray, "name") %>% filter(!is.na(full_name))

ind.gray <- read_csv(arch("data/donations/gray_check.csv"), show_col_types = FALSE) %>%
  filter(is.na(drop)) %>%
  mutate(year = year(ymd(contribution_receipt_date)))

ind.gray <- match_to_board(ind.gray, board_keys(gray, gray.names, "name", "year"), "gray")


# combine -----------------------------------------------------------------------------------

## `committee_name...2` relies on readr >= 2.0 name repair of the duplicated
## committee_name column in the FEC download; fail loudly if that ever changes.
keep_cols <- function(d, net) {
  stopifnot("committee_name...2" %in% names(d))
  d %>% mutate(network = net) %>%
    select(contributor_first_name:contributor_last_name, committee_id, committee_name = `committee_name...2`,
           year, contribution_receipt_amount, network)
}
ind <- bind_rows(keep_cols(ind.gray, "gray"), keep_cols(ind.nexstar, "nexstar"), keep_cols(ind.sinclair, "sinclair"))

## intermediate file: cleaned individual donations by officers and directors
write_csv(ind, arch("data/donations/ind_donations.csv"))


## DIME recipients file (Bonica, Database on Ideology, Money in Politics, and Elections), NOT included in this
## archive because of size. Download the recipients file covering the 1979-2024 cycles from
## https://data.stanford.edu/dime and save it as data/dime/dime_recipients_1979_2024.csv
cands <- read_csv(arch("data/dime/dime_recipients_1979_2024.csv"), guess_max = 1e6, show_col_types = FALSE)

cands <- select(cands, cycle, lname:fname, party, state, seat, district, Cand.ID, FEC.ID, NID, icpsr = ICPSR2) %>% filter(Cand.ID != "")
cands <- cands %>%
  ungroup %>%
  group_by(cycle, Cand.ID) %>%
  filter(row_number() == 1)
cands <- filter(cands, cycle >= 2010 & cycle <= 2022)
cands.dist <- cands %>%
  ungroup %>%
  distinct(FEC.ID, .keep_all = TRUE)

party_from_dime <- function(d) d %>% ungroup %>% mutate(party_align = case_when(
  party == "200" ~ "Republican",
  party == "100" ~ "Democrat",
  TRUE ~ "Other"))

fed_seats <- c("federal:house", "federal:senate", "federal:president")
ind <- left_join(ind, cands.dist, by = c("committee_id" = "FEC.ID"))
ind.cands <- ind %>% filter(seat %in% fed_seats) %>% party_from_dime
ind.cmtes <- ind %>% filter(is.na(seat) | !(seat %in% fed_seats))

## hand label R or D committees not matched to a DIME federal candidate. Short tokens need word
## boundaries (so "DEM" does not match DEMINT, nor "RNC" GOVERNANCE). BARVE = Kumar Barve (D, MD-08 2016).
dem_pattern <- "DEMOCRAT|\\bDSCC\\b|\\bDCCC\\b|\\bDEMS?\\b|\\bBARVE\\b"
rep_pattern <- paste0("TRUMP|REPUBLICAN|\\bNRCC\\b|\\bNRSC\\b|\\bRNC\\b|TEAM RYAN|TED CRUZ|WINRED|MCCARTHY|BOEHNER|ROMNEY|",
                      "CONSERVATIVE|TEA PARTY|\\bGOP\\b|DAINES|RIFLE|\\bGUNS?\\b|",
                      "GREAT AMERICA|STOP HILLARY|RYAN-NRCC|SENATE CONSERVATIVES|JOBS GROWTH AND FREEDOM FUND|",
                      "RESPONSIBILITY AND FREEDOM|BOLTON PAC|MOONEY VICTORY")

cmtes <- tibble(pac_name = unique(ind.cmtes$committee_name)) %>%
  mutate(
    is_dem = grepl(dem_pattern, pac_name, ignore.case = TRUE),
    is_rep = grepl(rep_pattern, pac_name, ignore.case = TRUE),
    party_align = case_when(is_dem ~ "Democrat", is_rep ~ "Republican", TRUE ~ "Other"))
if (any(cmtes$is_dem & cmtes$is_rep)) {
  warning("Committee names matching both party patterns (coded Democrat): ",
          paste(cmtes$pac_name[cmtes$is_dem & cmtes$is_rep], collapse = "; "))
}
cmtes <- select(cmtes, pac_name, party_align)

ind.cmtes <- left_join(ind.cmtes, cmtes, by = c("committee_name" = "pac_name"))

ind.cmte.giving <- ind.cmtes %>%
  group_by(network, year, party_align) %>%
  summarize(total_ind_cmte_giving = sum(contribution_receipt_amount), .groups = "drop")

ind.cand.giving <- ind.cands %>%
  group_by(network, year, party_align) %>%
  summarize(total_ind_cand_giving = sum(contribution_receipt_amount), .groups = "drop")


# PAC contributions -------------------------------------------------------------------------

read_pac <- function(g) read_csv(arch(sprintf("data/donations/%s_pac.csv", g)), show_col_types = FALSE) %>%
  select(recipient_name, recipient_committee_id, disbursement_amount, disbursement_date)

sinclair.pac <- read_pac("sinclair")
sinclair.pac.cands <- inner_join(sinclair.pac, cands.dist, by = c("recipient_committee_id" = "FEC.ID"))
sinclair.pac.pacs  <- sinclair.pac %>% filter(!(recipient_committee_id %in% sinclair.pac.cands$recipient_committee_id))

nexstar.pac <- read_pac("nexstar")
nexstar.pac.cands <- inner_join(nexstar.pac, cands.dist, by = c("recipient_committee_id" = "FEC.ID"))
nexstar.pac.pacs  <- nexstar.pac %>% filter(!(recipient_committee_id %in% nexstar.pac.cands$recipient_committee_id))

## Hand labels for PAC recipients not matched to a DIME candidate.
pac_parties <- tribble(
  ~pac,                                          ~party_align,
  ## nexstar
  "BIG EASY COMMITTEE",                          "Democrat",   # Landrieu/LA Dems JFC
  "LUJAN/LOBO VICTORY FUND",                     "Democrat",   # Ben Ray Lujan
  "GOODLATTE VICTORY COMMITTEE",                 "Republican",
  "DONALD J. TRUMP FOR PRESIDENT, INC.",         "Republican",
  "TEAM RYAN",                                   "Republican",
  "WALDEN VICTORY FUND",                         "Republican",
  "SCALISE LEADERSHIP FUND",                     "Republican",
  "MCCARTHY VICTORY FUND",                       "Republican",
  "MCCONNELL FOR MAJORITY LEADER COMMITTEE",     "Republican",
  "DURBIN VICTORY FUND",                         "Democrat",
  "TEAM JOYCE FOR PENNSYLVANIA",                 "Republican",
  "GREG PENCE VICTORY",                          "Republican",
  "LONG TEAM",                                   "Republican",
  "BRADY VICTORY FUND",                          "Republican",
  "GREG PIERCE FOR CONGRESS COMMITTEE",          "Democrat",
  "HOYER'S MAJORITY FUND",                       "Democrat",
  ## sinclair
  "MCCONNELL VICTORY KENTUCKY",                  "Republican",
  "HAGAN VICTORY FUND",                          "Democrat",
  "RIPLEY, CHRISTOPHER",                         "Other",      # Sinclair CEO, not a partisan PAC
  "DSCC",                                        "Democrat",
  "MCMORRIS RODGERS AMERICAN DREAM PROJECT; THE","Republican",
  "MIDWEST NORTH STARS",                         "Other",
  "HANSON, REBECCA JEAN",                        "Other",      # individual
  "ADAM KINZINGER - FUTURE 1ST COMMITTEE",       "Republican"
) %>% distinct(pac, .keep_all = TRUE)

## Recipients that are neither DIME-matched nor hand-labelled are coded "Other" and reported, so they
## can be hand-coded (none with the 1979-2024 DIME file).
label_pacs <- function(d, net) {
  d <- left_join(d, pac_parties, by = c("recipient_name" = "pac")) %>% mutate(network = net)
  unl <- d %>% filter(is.na(party_align))
  if (nrow(unl) > 0) message(sprintf("%s PAC: %d unlabelled recipients, $%s, coded Other",
                                     net, n_distinct(unl$recipient_name), format(sum(unl$disbursement_amount), big.mark = ",")))
  d %>% mutate(party_align = replace_na(party_align, "Other"), unlabelled = recipient_name %in% unl$recipient_name)
}
sinclair.pac.pacs <- label_pacs(sinclair.pac.pacs, "sinclair")
nexstar.pac.pacs  <- label_pacs(nexstar.pac.pacs, "nexstar")


sinclair.pac.cands <- party_from_dime(sinclair.pac.cands) %>% mutate(network = "sinclair")
nexstar.pac.cands  <- party_from_dime(nexstar.pac.cands)  %>% mutate(network = "nexstar")

pac.contribs <- bind_rows(nexstar.pac.cands, nexstar.pac.pacs, sinclair.pac.cands, sinclair.pac.pacs) %>%
  mutate(year = year(ymd(disbursement_date))) %>%
  group_by(network, year, party_align) %>%
  summarize(total_pac_giving = sum(disbursement_amount), .groups = "drop")


# summarize ---------------------------------------------------------------------------------

giving <- full_join(ind.cand.giving, pac.contribs, by = c("network", "year", "party_align")) %>%
  full_join(ind.cmte.giving, by = c("network", "year", "party_align")) %>%
  mutate(across(c(total_ind_cand_giving, total_pac_giving, total_ind_cmte_giving), ~replace_na(.x, 0))) %>%
  mutate(all_giving = total_ind_cand_giving + total_pac_giving + total_ind_cmte_giving,
         network = str_to_sentence(network)) %>%
  filter(year <= last_year)

year_breaks <- seq(2010, last_year, by = 2)

## figures/rr_cand_giving.pdf: individual giving by board members (candidates + committees)
giving %>%
  mutate(all_ind_giving = (total_ind_cand_giving + total_ind_cmte_giving) / 1000) %>%
  ggplot(aes(x = year, y = all_ind_giving, fill = party_align)) +
  geom_col() +
  facet_wrap(~network, ncol = 1) +
  scale_x_continuous(breaks = year_breaks) +
  scale_fill_manual(values = party_colours) +
  theme_bw() +
  theme(legend.title = element_blank()) +
  xlab("") +
  ylab("Amount Donated ($1000s)")

ggsave(file = arch("figures/rr_cand_giving.pdf"), units = "in", width = 6, height = 6)

## figures/rr_pac_giving.pdf: corporate PAC giving (Gray has no PAC)
giving %>%
  filter(network != "Gray") %>%
  mutate(total_pac_giving = total_pac_giving / 1000) %>%
  ggplot(aes(x = year, y = total_pac_giving, fill = party_align)) +
  geom_col() +
  facet_wrap(~network, ncol = 1) +
  scale_x_continuous(breaks = year_breaks) +
  scale_fill_manual(values = party_colours) +
  theme_bw() +
  theme(legend.title = element_blank()) +
  xlab("") +
  ylab("Amount Donated ($1000s)")

ggsave(file = arch("figures/rr_pac_giving.pdf"), units = "in", width = 6, height = 4)
