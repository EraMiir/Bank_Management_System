# How to Run Pi-bank

```powershell
cd $HOME\Desktop\Bank_Management_System
python benchmark.py
```

The site opens at http://127.0.0.1:8000. Passwords: admins `surname!2026`, clients `surname_firstname`.

If an older version of the project was run on this computer before, the script asks to rebuild the database: press Enter. The same thing by hand: `python benchmark.py --reset`.

## Admins (4)

| Username | Password | Name | Position | Branch |
|---|---|---|---|---|
| `admin_miir` | `miir!2026` | Yerassyl Miir | System Administrator | Almaty Central |
| `admin_imatai` | `imatai!2026` | Sultangali Imatai | System Administrator | Almaty Central |
| `admin_assyl` | `assyl!2026` | Bakdaulet Assyl | System Administrator | Almaty Central |
| `admin_anuarbekov` | `anuarbekov!2026` | Iliyas Anuarbekov | System Administrator | Almaty Central |

## Clients (43)

| Username | Password | Name | Branch | Accounts | Notes |
|---|---|---|---|---|---|
| `aigerim.akhmetova1` | `akhmetova_aigerim` | Aigerim Akhmetova | Almaty Central | 1 | — |
| `erlan.mukanov2` | `mukanov_erlan` | Erlan Mukanov | Almaty Central | 1 | open loan; 1 late payment |
| `daniyar.kassenov3` | `kassenov_daniyar` | Daniyar Kassenov | Almaty Central | 2 | one account frozen |
| `kamila.akhmetova4` | `akhmetova_kamila` | Kamila Akhmetova | Almaty Medeu | 2 | open loan |
| `alikhan.akhmetov5` | `akhmetov_alikhan` | Alikhan Akhmetov | Almaty Medeu | 2 | — |
| `aruzhan.kassenova6` | `kassenova_aruzhan` | Aruzhan Kassenova | Astana | 3 | open loan |
| `bauyrzhan.kassenov7` | `kassenov_bauyrzhan` | Bauyrzhan Kassenov | Astana | 2 | — |
| `dinara.sadykova8` | `sadykova_dinara` | Dinara Sadykova | Astana | 1 | **login switched off**: the site refuses it; loan repaid; 1 late payment |
| `yerassyl.abdrakhmanov9` | `abdrakhmanov_yerassyl` | Yerassyl Abdrakhmanov | Shymkent | 2 | — |
| `akbota.abdrakhmanova10` | `abdrakhmanova_akbota` | Akbota Abdrakhmanova | Karaganda | 2 | loan repaid; 1 late payment |
| `nursultan.abdrakhmanov11` | `abdrakhmanov_nursultan` | Nursultan Abdrakhmanov | Almaty Central | 2 | one account frozen |
| `zarina.zhumabayeva12` | `zhumabayeva_zarina` | Zarina Zhumabayeva | Almaty Central | 3 | — |
| `miras.serikov13` | `serikov_miras` | Miras Serikov | Almaty Central | 2 | — |
| `togzhan.sadykova14` | `sadykova_togzhan` | Togzhan Sadykova | Almaty Medeu | 2 | — |
| `sanzhar.ismailov15` | `ismailov_sanzhar` | Sanzhar Ismailov | Almaty Medeu | 3 | loan rejected |
| `ainur.tokayeva16` | `tokayeva_ainur` | Ainur Tokayeva | Astana | 3 | loan application waiting for approval |
| `dias.mukanov17` | `mukanov_dias` | Dias Mukanov | Astana | 1 | loan rejected |
| `malika.abdrakhmanova18` | `abdrakhmanova_malika` | Malika Abdrakhmanova | Astana | 1 | open loan; 2 late payments |
| `adil.nurpeisov19` | `nurpeisov_adil` | Adil Nurpeisov | Shymkent | 2 | loan application waiting for approval |
| `tomiris.nurpeisova20` | `nurpeisova_tomiris` | Tomiris Nurpeisova | Karaganda | 2 | — |
| `rauan.akhmetov21` | `akhmetov_rauan` | Rauan Akhmetov | Almaty Central | 3 | **login switched off**: the site refuses it |
| `ayala.sadykova22` | `sadykova_ayala` | Ayala Sadykova | Almaty Central | 3 | open loan |
| `temirlan.akhmetov23` | `akhmetov_temirlan` | Temirlan Akhmetov | Almaty Central | 1 | open loan |
| `inkar.kassenova24` | `kassenova_inkar` | Inkar Kassenova | Almaty Medeu | 3 | loan application waiting for approval |
| `bekzat.mukanov25` | `mukanov_bekzat` | Bekzat Mukanov | Almaty Medeu | 2 | loan rejected |
| `sabina.ismailova26` | `ismailova_sabina` | Sabina Ismailova | Astana | 2 | loan rejected |
| `alisher.ismailov27` | `ismailov_alisher` | Alisher Ismailov | Astana | 1 | loan repaid; 3 late payments |
| `moldir.kassenova28` | `kassenova_moldir` | Moldir Kassenova | Astana | 2 | loan rejected; one account frozen |
| `askar.tokayev29` | `tokayev_askar` | Askar Tokayev | Shymkent | 3 | loan repaid; 3 late payments |
| `dilnaz.zhumabayeva30` | `zhumabayeva_dilnaz` | Dilnaz Zhumabayeva | Karaganda | 1 | — |
| `zhandos.abdrakhmanov31` | `abdrakhmanov_zhandos` | Zhandos Abdrakhmanov | Almaty Central | 2 | open loan; 1 late payment |
| `kamshat.kassenova32` | `kassenova_kamshat` | Kamshat Kassenova | Almaty Central | 3 | open loan |
| `nurbol.akhmetov33` | `akhmetov_nurbol` | Nurbol Akhmetov | Almaty Central | 2 | loan repaid; 1 late payment |
| `aisha.zhumabayeva34` | `zhumabayeva_aisha` | Aisha Zhumabayeva | Almaty Medeu | 1 | **login switched off**: the site refuses it; open loan; one account frozen |
| `galym.ismailov35` | `ismailov_galym` | Galym Ismailov | Almaty Medeu | 2 | — |
| `laura.mukanova36` | `mukanova_laura` | Laura Mukanova | Astana | 1 | loan rejected |
| `yernar.tokayev37` | `tokayev_yernar` | Yernar Tokayev | Astana | 1 | loan application waiting for approval |
| `asem.zhumabayeva38` | `zhumabayeva_asem` | Asem Zhumabayeva | Astana | 2 | loan repaid; 1 late payment |
| `marat.akhmetov39` | `akhmetov_marat` | Marat Akhmetov | Shymkent | 2 | — |
| `diana.nurpeisova40` | `nurpeisova_diana` | Diana Nurpeisova | Karaganda | 2 | open loan |
| `arailym.satybaldy41` | `satybaldy_arailym` | Arailym Satybaldy | Almaty Central | 2 | new client (joined 9 Dec) |
| `nurlybek.zhaksylyk42` | `zhaksylyk_nurlybek` | Nurlybek Zhaksylyk | Astana | 2 | new client (joined 9 Dec) |
| `saltanat.rakhimova43` | `rakhimova_saltanat` | Saltanat Rakhimova | Almaty Medeu | 1 | new client (joined 9 Dec) |
