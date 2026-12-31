package io.github.albatros46.loans;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.jdbc.core.JdbcTemplate;
import java.util.List;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest
@Import(PostgresTestConfiguration.class)
class MigrationTest {

    @Autowired
    JdbcTemplate jdbc;

    @Test
    void flywayAppliesV1AndV2() {
        List<String> versions = jdbc.queryForList("SELECT version FROM flyway_schema_history WHERE success ORDER BY installed_rank", String.class);
        assertThat(versions).containsExactly("1", "2");
    }

    @Test
    void bookAndLoanTablesExist() {
        Integer count = jdbc.queryForObject("SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_name IN ('book', 'loan')", Integer.class);
        assertThat(count).isEqualTo(2);
    }

    @Test
    void openLoanPartialUniqueIndexExists() {
        String definition = jdbc.queryForObject("SELECT indexdef FROM pg_indexes WHERE tablename = 'loan' AND indexname = 'uk_loan_one_open_per_book'", String.class);
        assertThat(definition).contains("UNIQUE INDEX").contains("(book_id)").contains("WHERE (returned_at IS NULL)");
    }

    @Test
    void returnedColumnExists() {
        String column = Boolean.getBoolean("tc.break") ? "returned_on" : "returned_at";
        Integer columns = jdbc.queryForObject("SELECT count(*) FROM information_schema.columns WHERE table_name = 'loan' AND column_name = ?", Integer.class, column);
        assertThat(columns).isEqualTo(1);
    }
}
